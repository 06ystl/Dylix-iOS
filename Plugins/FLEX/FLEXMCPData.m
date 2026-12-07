#import "FLEXMCPData.h"
#import <sqlite3.h>
#import <math.h>
#import <limits.h>

static BOOL ByteIndex(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID() &&
           isfinite([value doubleValue]) && [value doubleValue] >= 0 &&
           floor([value doubleValue]) == [value doubleValue] && [value doubleValue] <= 9007199254740991.0;
}

static NSDictionary *Encoded(NSData *data, NSString *encoding) {
    if ([encoding isEqual:@"auto"] || [encoding isEqual:@"utf8"]) {
        NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if (text) return @{@"encoding": @"utf8", @"text": text, @"binary": @NO};
        if ([encoding isEqual:@"utf8"]) return nil;
        encoding = @"base64";
    }
    if ([encoding isEqual:@"base64"]) return @{@"encoding": encoding, @"base64": [data base64EncodedStringWithOptions:0], @"binary": @YES};
    const unsigned char *bytes = data.bytes;
    char *hex = malloc(MAX((NSUInteger)1, data.length * 2));
    const char *digits = "0123456789abcdef";
    for (NSUInteger i = 0; i < data.length; i++) { hex[i * 2] = digits[bytes[i] >> 4]; hex[i * 2 + 1] = digits[bytes[i] & 15]; }
    NSString *text = [[NSString alloc] initWithBytesNoCopy:hex length:data.length * 2 encoding:NSASCIIStringEncoding freeWhenDone:YES];
    return @{@"encoding": @"hex", @"hex": text, @"binary": @YES};
}

static int ReadAuthorizer(void *context, int action, const char *first, const char *second, const char *database, const char *trigger) {
    switch (action) {
        case SQLITE_SELECT: case SQLITE_READ: case SQLITE_RECURSIVE: return SQLITE_OK;
        case SQLITE_FUNCTION: return second && !strcasecmp(second, "load_extension") ? SQLITE_DENY : SQLITE_OK;
        case SQLITE_PRAGMA:
            for (NSString *name in @[@"table_info", @"table_xinfo", @"index_list", @"index_info", @"index_xinfo", @"foreign_key_list", @"database_list", @"table_list"]) {
                if (first && !strcasecmp(first, name.UTF8String)) return SQLITE_OK;
            }
            return SQLITE_DENY;
        default: return SQLITE_DENY;
    }
}
static int QueryProgress(void *context) { return CFAbsoluteTimeGetCurrent() > *(CFAbsoluteTime *)context; }

@implementation FLEXMCPData
+ (NSDictionary *)networkBody:(NSData *)body options:(NSDictionary *)options offsetKey:(NSString *)key error:(NSString **)error {
    NSString *encoding = options[@"body_encoding"] ?: @"auto";
    id offsetValue = options[key] ?: @0, limitValue = options[@"body_limit"] ?: @16384;
    if (![@[@"auto", @"utf8", @"base64", @"hex"] containsObject:encoding] || !ByteIndex(offsetValue) || !ByteIndex(limitValue) ||
        ![limitValue unsignedIntegerValue] || [limitValue unsignedIntegerValue] > 131072) {
        if (error) *error = @"body 编码或分页无效；body_limit 为 1–131072 字节"; return nil;
    }
    if (!body.length) return @{@"available": @NO};
    NSUInteger offset = [offsetValue unsignedIntegerValue], limit = [limitValue unsignedIntegerValue];
    if (offset > body.length) { if (error) *error = [key stringByAppendingString:@" 超过缓存 body 大小"]; return nil; }
    NSData *page = [body subdataWithRange:NSMakeRange(offset, MIN(limit, body.length - offset))];
    NSMutableDictionary *result = [Encoded(page, encoding) mutableCopy];
    if (!result) { if (error) *error = @"该 body 范围不是完整 UTF-8 文本，请使用 base64 或 hex"; return nil; }
    NSUInteger next = offset + page.length;
    [result addEntriesFromDictionary:@{@"available": @YES, @"totalBytes": @(body.length), @"offset": @(offset),
                                     @"bytesRead": @(page.length), @"next_offset": @(next), @"has_more": next < body.length ? @YES : @NO,
                                     @"truncated": offset || next < body.length ? @YES : @NO}];
    return result;
}

+ (NSDictionary *)readFile:(NSString *)path options:(NSDictionary *)options error:(NSString **)error {
    NSString *encoding = options[@"encoding"] ?: @"utf8";
    if (![@[@"utf8", @"base64", @"hex"] containsObject:encoding]) { if (error) *error = @"encoding 应为 utf8、base64 或 hex"; return nil; }
    for (NSString *key in @[@"offset", @"limit"]) if (options[key] && !ByteIndex(options[key])) { if (error) *error = @"offset / limit 必须是非负整数字节数"; return nil; }
    NSUInteger limit = options[@"limit"] ? [options[@"limit"] unsignedIntegerValue] : 131072;
    if (!limit || limit > 524288) { if (error) *error = @"单次读取范围为 1–524288 字节；更大文件请分页读取"; return nil; }
    if (options[@"tail"] && ![options[@"tail"] isKindOfClass:NSNumber.class]) { if (error) *error = @"tail 必须是布尔值"; return nil; }
    BOOL tail = [options[@"tail"] boolValue];
    if (tail && options[@"offset"]) { if (error) *error = @"tail 与 offset 不能同时使用"; return nil; }
    NSFileHandle *file = [NSFileHandle fileHandleForReadingFromURL:[NSURL fileURLWithPath:path] error:nil];
    if (!file) { if (error) *error = @"文件无法打开"; return nil; }
    unsigned long long size = 0, start = 0; NSData *data = nil;
    @try {
        size = [file seekToEndOfFile]; start = tail ? (size > limit ? size - limit : 0) : [options[@"offset"] unsignedLongLongValue];
        if (start > size) { if (error) *error = @"offset 超过文件大小，文件可能已轮转或截短；请重新读取末尾"; return nil; }
        [file seekToFileOffset:start]; data = [file readDataOfLength:(NSUInteger)MIN((unsigned long long)limit, size - start)];
    } @catch (NSException *exception) {
        if (error) *error = @"文件读取失败，请重新列出并读取"; return nil;
    } @finally { [file closeFile]; }
    NSUInteger head = 0, used = data.length;
    NSMutableDictionary *result = nil;
    if ([encoding isEqual:@"utf8"]) {
        // Preserve the existing UTF-8 byte cursor behavior at split characters.
        const unsigned char *bytes = data.bytes; NSUInteger length = data.length;
        if (start) while (head < MIN((NSUInteger)3, length) && (bytes[head] & 0xc0) == 0x80) head++;
        NSString *text = nil;
        for (NSUInteger trim = 0; trim <= MIN((NSUInteger)3, length - head); trim++) {
            if (trim && start + length >= size) break;
            used = length - head - trim; text = [[NSString alloc] initWithBytes:bytes + head length:used encoding:NSUTF8StringEncoding];
            if (text) break;
        }
        if (!text) { if (error) *error = @"该范围不是有效 UTF-8 文本；二进制文件请使用 base64 或 hex"; return nil; }
        result = [@{@"text": text, @"encoding": @"utf8"} mutableCopy];
    } else result = [Encoded(data, encoding) mutableCopy];
    unsigned long long next = start + head + used;
    if (next == start && next < size) { if (error) *error = @"读取范围太小，无法容纳完整 UTF-8 字符；请增大 limit"; return nil; }
    [result addEntriesFromDictionary:@{@"totalBytes": @(size), @"offset": @(start + head), @"bytesRead": @(used),
                                     @"next_offset": @(next), @"has_more": next < size ? @YES : @NO,
                                     @"truncated": start + head || next < size ? @YES : @NO, @"tail": tail ? @YES : @NO,
                                     @"modifiedAt": @([[NSFileManager.defaultManager attributesOfItemAtPath:path error:nil][NSFileModificationDate] timeIntervalSince1970])}];
    return result;
}

+ (NSDictionary *)querySQLite:(NSString *)path options:(NSDictionary *)options error:(NSString **)error {
    NSString *sql = options[@"sql"]; NSArray *parameters = options[@"parameters"] ?: @[];
    id offsetValue = options[@"offset"] ?: @0, limitValue = options[@"limit"] ?: @100;
    if (![sql isKindOfClass:NSString.class] || !sql.length || [sql containsString:@"\0"] ||
        [sql lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 32768 || ![parameters isKindOfClass:NSArray.class] ||
        !ByteIndex(offsetValue) || !ByteIndex(limitValue) || ![limitValue unsignedIntegerValue] || [limitValue unsignedIntegerValue] > 500) {
        if (error) *error = @"SQLite 参数无效；sql 最多 32768 字节，limit 为 1–500 行"; return nil;
    }
    sqlite3 *db = NULL; sqlite3_stmt *statement = NULL;
    if (sqlite3_open_v2(path.UTF8String, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, NULL) != SQLITE_OK) {
        if (error) *error = [NSString stringWithFormat:@"SQLite 打开失败：%s", db ? sqlite3_errmsg(db) : "unavailable"];
        if (db) sqlite3_close(db); return nil;
    }
    @try {
        sqlite3_busy_timeout(db, 100); sqlite3_limit(db, SQLITE_LIMIT_LENGTH, 4 * 1024 * 1024);
        sqlite3_set_authorizer(db, ReadAuthorizer, NULL);
        CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + .5;
        sqlite3_progress_handler(db, 1000, QueryProgress, &deadline);
        const char *tail = NULL;
        if (sqlite3_prepare_v2(db, sql.UTF8String, -1, &statement, &tail) != SQLITE_OK) {
            if (error) *error = [NSString stringWithFormat:@"SQLite 查询无法准备：%s", sqlite3_errmsg(db)]; return nil;
        }
        if (!statement || !sqlite3_stmt_readonly(statement) || !sqlite3_column_count(statement)) {
            if (error) *error = @"仅允许返回结果的只读查询"; return nil;
        }
        if (tail && *tail) {
            sqlite3_stmt *extra = NULL; int status = sqlite3_prepare_v2(db, tail, -1, &extra, NULL);
            BOOL multiple = extra != NULL; if (extra) sqlite3_finalize(extra);
            if (status != SQLITE_OK || multiple) { if (error) *error = @"一次仅允许一条只读 SQL 查询"; return nil; }
        }
        if ((NSUInteger)sqlite3_bind_parameter_count(statement) != parameters.count) { if (error) *error = @"SQL 占位符与 parameters 数量不一致"; return nil; }
        for (NSUInteger i = 0; i < parameters.count; i++) {
            id value = parameters[i]; int index = (int)i + 1, status = SQLITE_MISMATCH;
            if (value == NSNull.null) status = sqlite3_bind_null(statement, index);
            else if ([value isKindOfClass:NSString.class]) { NSData *text = [value dataUsingEncoding:NSUTF8StringEncoding]; status = sqlite3_bind_text(statement, index, text.length ? text.bytes : "", (int)text.length, SQLITE_TRANSIENT); }
            else if ([value isKindOfClass:NSNumber.class] && isfinite([value doubleValue])) {
                if (strchr("fd", [value objCType][0])) status = sqlite3_bind_double(statement, index, [value doubleValue]);
                else if ([value compare:@(LLONG_MAX)] != NSOrderedDescending) status = sqlite3_bind_int64(statement, index, [value longLongValue]);
            } else if ([value isKindOfClass:NSDictionary.class] && [value[@"base64"] isKindOfClass:NSString.class] && [value count] == 1) {
                NSData *bytes = [[NSData alloc] initWithBase64EncodedString:value[@"base64"] options:0];
                if (bytes) status = sqlite3_bind_blob(statement, index, bytes.length ? bytes.bytes : "", (int)bytes.length, SQLITE_TRANSIENT);
            }
            if (status != SQLITE_OK) { if (error) *error = @"SQL 参数类型或数值范围不支持"; return nil; }
        }
        NSMutableArray *columns = [NSMutableArray new], *rows = [NSMutableArray new];
        int count = sqlite3_column_count(statement);
        for (int i = 0; i < count; i++) [columns addObject:@(sqlite3_column_name(statement, i))];
        NSUInteger offset = [offsetValue unsignedIntegerValue], limit = [limitValue unsignedIntegerValue], skipped = 0;
        NSUInteger budget = [NSJSONSerialization dataWithJSONObject:columns options:0 error:nil].length;
        BOOL more = NO; int status = SQLITE_DONE;
        while ((status = sqlite3_step(statement)) == SQLITE_ROW) {
            if (skipped < offset) { skipped++; continue; }
            if (rows.count == limit) { more = YES; break; }
            NSMutableArray *row = [NSMutableArray new]; NSUInteger rowBytes = 0;
            for (int i = 0; i < count; i++) {
                id value = NSNull.null; int type = sqlite3_column_type(statement, i);
                if (type == SQLITE_INTEGER) value = @(sqlite3_column_int64(statement, i));
                else if (type == SQLITE_FLOAT) { double n = sqlite3_column_double(statement, i); value = isfinite(n) ? @(n) : @{@"sqliteType": @"real", @"value": [NSString stringWithFormat:@"%g", n]}; }
                else if (type == SQLITE_TEXT || type == SQLITE_BLOB) {
                    NSUInteger size = (NSUInteger)sqlite3_column_bytes(statement, i), length = MIN(size, (NSUInteger)65536);
                    const void *bytes = type == SQLITE_TEXT ? (const void *)sqlite3_column_text(statement, i) : sqlite3_column_blob(statement, i);
                    NSData *data = [NSData dataWithBytes:bytes length:length];
                    NSString *text = type == SQLITE_TEXT && length == size ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
                    if (text) value = text;
                    else {
                        NSMutableDictionary *binary = [Encoded(data, @"base64") mutableCopy];
                        [binary addEntriesFromDictionary:@{@"sqliteType": type == SQLITE_TEXT ? @"text" : @"blob", @"bytesRead": @(length), @"totalBytes": @(size), @"truncated": length < size ? @YES : @NO}]; value = binary;
                    }
                }
                [row addObject:value]; rowBytes += [NSJSONSerialization dataWithJSONObject:@[value] options:0 error:nil].length;
                if (budget + rowBytes > 512 * 1024) break;
            }
            if (budget + rowBytes > 512 * 1024) {
                if (!rows.count) { if (error) *error = @"单行结果过大，请减少列或用 substr 分段读取"; return nil; }
                more = YES; break;
            }
            budget += rowBytes; [rows addObject:row];
        }
        if (status != SQLITE_ROW && status != SQLITE_DONE) {
            if (error) *error = status == SQLITE_INTERRUPT ? @"SQLite 查询计算时间超过 0.5 秒，请缩小范围或加 WHERE/LIMIT" : [NSString stringWithFormat:@"SQLite 查询失败：%s", sqlite3_errmsg(db)]; return nil;
        }
        return @{@"columns": columns, @"rows": rows, @"offset": @(offset), @"next_offset": @(offset + rows.count), @"has_more": more ? @YES : @NO, @"readOnly": @YES};
    } @finally { if (statement) sqlite3_finalize(statement); sqlite3_close(db); }
}
@end
