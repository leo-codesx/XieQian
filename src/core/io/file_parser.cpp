#include "xieqian/core/io/file_parser.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstddef>
#include <cstdlib>
#include <exception>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <sstream>
#include <system_error>
#include <utility>
#include <vector>

namespace xieqian::core {
namespace {

// 权重缺失 / 无法解析 / 非正数时的回落值：1.0 → 千分位整数 1000。
constexpr Weight kDefaultWeight = kWeightScale;
// 温和上限：真实名单文件远小于此；误选视频/安装包时在读入内存之前就拒绝，避免一次性读爆。
constexpr std::size_t kMaxFileBytes = 32u * 1024u * 1024u;
// 解析人数上限：继续挡住“超大文本被拆成海量姓名”的最坏情况。
constexpr std::size_t kMaxParticipants = 100000;

std::string trim(const std::string &value)
{
    const char *whitespace = " \t\r\n";
    const auto first = value.find_first_not_of(whitespace);
    if (first == std::string::npos) {
        return {};
    }
    const auto last = value.find_last_not_of(whitespace);
    return value.substr(first, last - first + 1);
}

std::vector<std::string> splitFields(const std::string &line)
{
    std::vector<std::string> fields;
    std::string field;
    for (const char ch : line) {
        if (ch == ',') {
            fields.push_back(trim(field));
            field.clear();
        } else {
            field.push_back(ch);
        }
    }
    fields.push_back(trim(field));
    return fields;
}

std::vector<std::string> splitTokens(const std::string &line)
{
    std::vector<std::string> tokens;
    std::string token;
    for (const char ch : line) {
        if (ch == ',' || std::isspace(static_cast<unsigned char>(ch)) != 0) {
            if (!token.empty()) {
                tokens.push_back(token);
                token.clear();
            }
        } else {
            token.push_back(ch);
        }
    }
    if (!token.empty()) {
        tokens.push_back(token);
    }
    return tokens;
}

void stripUtf8Bom(std::string &line)
{
    const std::string bom = "\xEF\xBB\xBF";
    if (line.compare(0, bom.size(), bom) == 0) {
        line.erase(0, bom.size());
    }
}

// 二进制垃圾（NUL、除 Tab/CR/LF 外的 C0 控制字符、DEL）不能按文本解析。
// 未经 UI 解码的 UTF-16 文本也会命中；明确报错比让乱码进名单安全。
bool containsBinaryData(const std::string &text)
{
    for (const char ch : text) {
        const unsigned char byte = static_cast<unsigned char>(ch);
        if (byte == 0 || byte == 0x7F) {
            return true;
        }
        if (byte < 0x20 && byte != '\t' && byte != '\r' && byte != '\n') {
            return true;
        }
    }
    return false;
}

// 奇数个引号说明该行被截断（导出中断 / 手工编辑损坏），继续拆会把半个字段当成姓名。
bool hasUnbalancedQuotes(const std::string &line)
{
    return std::count(line.begin(), line.end(), '"') % 2 != 0;
}

// UI 层解码失败会留下 U+FFFD（UTF-8: EF BF BD）：出现即说明该文件并非当前编码的文本，
// 继续解析只会得到一堆乱码姓名，不如给出明确错误。
bool containsReplacementChar(const std::string &text)
{
    return text.find("\xEF\xBF\xBD") != std::string::npos;
}

// 非空文本却只有空白、换行或分隔符：没有任何姓名可解析。
// 0 字节空文件不适用此判断，保持既有“成功 + 空名单”的契约。
bool isBlankText(const std::string &text)
{
    return std::all_of(text.begin(), text.end(), [](unsigned char ch) {
        return ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n' || ch == ',' || ch == '\f' ||
               ch == '\v';
    });
}

// CSV 权重列按十进制解析（如 2.5 → 2500），有效正数按千分位四舍五入后夹到
// [kMinWeightMilli, kMaxWeightMilli]；缺失 / 无法解析 / 非正数（含溢出成 Inf 的字面量）
// 一律回落 1000。输出是整数，后续抽奖不再接触浮点权重。
Weight parseWeight(const std::string &value)
{
    if (value.empty()) {
        return kDefaultWeight;
    }

    char *end = nullptr;
    const double parsed = std::strtod(value.c_str(), &end);
    if (end == value.c_str() || *end != '\0' || !std::isfinite(parsed) || parsed <= 0.0) {
        return kDefaultWeight;
    }

    // 先按有效正数的边界夹紧再四舍五入：极大值（如 1e9）直接落到上限，
    // 避免 parsed * kWeightScale 溢出后再交给 std::llround 产生实现定义行为。
    constexpr double kMinWeight = static_cast<double>(kMinWeightMilli) / static_cast<double>(kWeightScale);
    constexpr double kMaxWeight = static_cast<double>(kMaxWeightMilli) / static_cast<double>(kWeightScale);
    if (parsed <= kMinWeight) {
        return kMinWeightMilli;
    }
    if (parsed >= kMaxWeight) {
        return kMaxWeightMilli;
    }

    const double scaled = parsed * static_cast<double>(kWeightScale);
    const auto rounded = static_cast<Weight>(std::llround(scaled));
    return std::clamp<Weight>(rounded, kMinWeightMilli, kMaxWeightMilli);
}

bool isHeaderLine(const std::string &line)
{
    return line.find("姓名") != std::string::npos;
}

}  // namespace

bool FileParser::usesCsvFormat(const std::string &filePath)
{
    try {
        std::string extension = std::filesystem::path(filePath).extension().string();
        std::transform(extension.begin(), extension.end(), extension.begin(), [](unsigned char ch) {
            return static_cast<char>(std::tolower(ch));
        });
        return extension == ".csv";
    } catch (const std::exception &) {
        // 路径无法解析时按非 CSV 处理，不向调用方抛异常。
        return false;
    }
}

bool FileParser::parseFile(const std::string &filePath, Roster &roster)
{
    lastError_.clear();

    // 只接受常规文件：目录、管道、设备文件用 readAll 读取可能永久阻塞或瞬间吃光内存。
    std::error_code typeError;
    const std::filesystem::file_status status = std::filesystem::status(filePath, typeError);
    if (!typeError && !std::filesystem::is_regular_file(status)) {
        lastError_ = "不是常规文件: " + filePath;
        return false;
    }

    // 读入内存前先按文件大小拦截：istreambuf_iterator 会把整个文件读进 string，
    // 没有上限时误选大文件（视频/安装包）会把内存吃光。
    std::error_code sizeError;
    const auto fileSize = std::filesystem::file_size(filePath, sizeError);
    if (!sizeError && fileSize > kMaxFileBytes) {
        lastError_ = "文件过大（上限 32 MB）: " + filePath;
        return false;
    }

    try {
        std::ifstream file(filePath, std::ios::binary);
        if (!file.is_open()) {
            lastError_ = "无法打开文件: " + filePath;
            return false;
        }

        const std::string content((std::istreambuf_iterator<char>(file)),
                                  std::istreambuf_iterator<char>());
        if (file.bad()) {
            lastError_ = "读取文件失败: " + filePath;
            return false;
        }

        return parseText(content, usesCsvFormat(filePath), roster);
    } catch (const std::exception &error) {
        // 文件系统/内存异常不向调用方抛出（UI 在 QtConcurrent 里调用，抛出会终止进程）。
        lastError_ = std::string("读取文件失败: ") + error.what();
        return false;
    }
}

bool FileParser::parseText(const std::string &text, bool csvMode, Roster &roster)
{
    lastError_.clear();

    // 上限判断放在解析与逐字节扫描之前，超大文本连扫都不扫。
    if (text.size() > kMaxFileBytes) {
        lastError_ = "文件过大（上限 32 MB），已停止解析";
        return false;
    }
    if (containsBinaryData(text)) {
        lastError_ = "文件包含二进制内容，无法按文本解析";
        return false;
    }
    if (containsReplacementChar(text)) {
        lastError_ = "文件包含无法解码的字符，请另存为 UTF-8 后重试";
        return false;
    }

    try {
        std::istringstream stream(text);
        std::vector<Participant> parsed;
        std::string line;
        std::size_t lineNumber = 0;
        bool headerChecked = false;
        // CSV 列数基准：有表头时取表头列数，无表头时取第一行列数；
        // 数据行“多出列”说明该行错位（姓名里含未加引号的逗号等），必须拒绝，
        // 否则学号/分组会填到错误的人身上；“少列”（缺尾部可选列）沿用既有宽容语义补齐。
        std::size_t expectedColumns = 0;

        while (std::getline(stream, line)) {
            ++lineNumber;
            if (lineNumber == 1) {
                stripUtf8Bom(line);
            }
            line = trim(line);
            if (line.empty()) {
                continue;
            }

            if (!headerChecked) {
                headerChecked = true;
                if (isHeaderLine(line)) {
                    if (csvMode) {
                        expectedColumns = splitFields(line).size();
                    }
                    continue;
                }
            }

            if (csvMode) {
                if (hasUnbalancedQuotes(line)) {
                    lastError_ = "第 " + std::to_string(lineNumber) + " 行引号未闭合";
                    return false;
                }

                const std::vector<std::string> fields = splitFields(line);
                if (expectedColumns == 0) {
                    expectedColumns = fields.size();
                } else if (fields.size() > expectedColumns) {
                    lastError_ = "第 " + std::to_string(lineNumber) + " 行列数不一致（期望 " +
                                 std::to_string(expectedColumns) + " 列，实际 " +
                                 std::to_string(fields.size()) + " 列）";
                    return false;
                }

                if (fields.empty() || fields[0].empty()) {
                    lastError_ = "第 " + std::to_string(lineNumber) + " 行缺少姓名";
                    return false;
                }

                Participant participant;
                participant.name = fields[0];
                if (fields.size() > 1) {
                    participant.studentId = fields[1];
                }
                if (fields.size() > 2) {
                    participant.group = fields[2];
                }
                if (fields.size() > 3) {
                    participant.weight = parseWeight(fields[3]);
                }
                if (parsed.size() >= kMaxParticipants) {
                    lastError_ = "名单人数超过上限（" + std::to_string(kMaxParticipants) + " 人）";
                    return false;
                }
                parsed.push_back(std::move(participant));
                continue;
            }

            for (const std::string &token : splitTokens(line)) {
                if (parsed.size() >= kMaxParticipants) {
                    lastError_ = "名单人数超过上限（" + std::to_string(kMaxParticipants) + " 人）";
                    return false;
                }
                Participant participant;
                participant.name = token;
                parsed.push_back(std::move(participant));
            }
        }

        // 非空文件却只有空白/分隔符：明确报错，不静默清空名单。
        // （0 字节空文件与仅有表头的文件保持既有契约：成功 + 空名单。）
        if (parsed.empty() && !text.empty() && isBlankText(text)) {
            lastError_ = "文件中没有有效姓名";
            return false;
        }

        roster.clear();
        for (const Participant &participant : parsed) {
            roster.add(participant);
        }
        return true;
    } catch (const std::exception &error) {
        // 与 parseFile 同理：解析路径不把异常抛给调用方。
        lastError_ = std::string("解析文件失败: ") + error.what();
        return false;
    }
}

const std::string &FileParser::lastError() const
{
    return lastError_;
}

}  // namespace xieqian::core
