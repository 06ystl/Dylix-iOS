#import <Foundation/Foundation.h>
#import <sqlite3.h>
#import <limits.h>
#import "FLEXMCPData.h"

static NSUInteger checks;
static void Check(BOOL condition, NSString *message) {
    checks++; if (!condition) { fprintf(stderr, "%s\n", message.UTF8String); exit(1); }
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSString *directory = [NSString stringWithUTF8String:argv[1]];
        const unsigned char raw[] = {0x08, 0x96, 0x01, 0x12, 0x04, 0xde, 0xad, 0xbe, 0xef};
        NSData *packet = [NSData dataWithBytes:raw length:sizeof(raw)];
        NSString *error = nil;
        NSDictionary *body = [FLEXMCPData networkBody:packet options:@{} offsetKey:@"response_offset" error:&error];
        Check(!error && [body[@"binary"] boolValue], @"Binary body metadata failed");
        Check([[[NSData alloc] initWithBase64EncodedString:body[@"base64"] options:0] isEqual:packet], @"Default binary body must preserve protobuf bytes");
        NSMutableData *joined = [NSMutableData new]; NSUInteger offset = 0;
        do {
            body = [FLEXMCPData networkBody:packet options:@{@"response_offset": @(offset), @"body_limit": @3, @"body_encoding": @"base64"} offsetKey:@"response_offset" error:&error];
            [joined appendData:[[NSData alloc] initWithBase64EncodedString:body[@"base64"] options:0]];
            offset = [body[@"next_offset"] unsignedIntegerValue];
        } while ([body[@"has_more"] boolValue]);
        Check([joined isEqual:packet], @"Body byte cursors lost bytes");
        body = [FLEXMCPData networkBody:packet options:@{@"request_offset": @3, @"body_limit": @3, @"body_encoding": @"hex"} offsetKey:@"request_offset" error:&error];
        Check([body[@"hex"] isEqual:@"1204de"] && [body[@"bytesRead"] intValue] == 3, @"Hex body page failed");
        Check(![[FLEXMCPData networkBody:nil options:@{} offsetKey:@"response_offset" error:&error][@"available"] boolValue], @"Missing cached body must remain unavailable");
        body = [FLEXMCPData networkBody:[@"hello" dataUsingEncoding:NSUTF8StringEncoding] options:@{} offsetKey:@"response_offset" error:&error];
        Check([body[@"text"] isEqual:@"hello"], @"Existing text body behavior changed");

        NSString *textPath = [directory stringByAppendingPathComponent:@"log.txt"], *binaryPath = [directory stringByAppendingPathComponent:@"packet.bin"];
        NSData *text = [@"中文ABC\n" dataUsingEncoding:NSUTF8StringEncoding];
        [text writeToFile:textPath atomically:YES]; [packet writeToFile:binaryPath atomically:YES];
        NSMutableString *textJoined = [NSMutableString new]; offset = 0;
        do {
            NSDictionary *page = [FLEXMCPData readFile:textPath options:@{@"offset": @(offset), @"limit": @5} error:&error];
            Check(page != nil, @"Existing UTF-8 pagination failed");
            [textJoined appendString:page[@"text"]]; offset = [page[@"next_offset"] unsignedIntegerValue];
            if (![page[@"has_more"] boolValue]) break;
        } while (YES);
        Check([textJoined isEqual:@"中文ABC\n"], @"UTF-8 pagination corrupted split characters");
        NSDictionary *page = [FLEXMCPData readFile:textPath options:@{@"encoding": @"base64", @"offset": @1, @"limit": @3} error:&error];
        Check([[[NSData alloc] initWithBase64EncodedString:page[@"base64"] options:0] isEqual:[text subdataWithRange:NSMakeRange(1, 3)]], @"Binary mode must not skip UTF-8 continuation bytes");
        page = [FLEXMCPData readFile:binaryPath options:@{@"encoding": @"hex"} error:&error];
        Check([page[@"hex"] isEqual:@"0896011204deadbeef"], @"Binary file hex read failed");
        error = nil; page = [FLEXMCPData readFile:binaryPath options:@{} error:&error];
        Check(!page && error.length, @"Default file mode must remain UTF-8");
        error = nil; page = [FLEXMCPData readFile:textPath options:@{@"tail": @YES, @"limit": @4} error:&error];
        Check([page[@"text"] isEqual:@"ABC\n"], @"Tail read changed");
        error = nil; page = [FLEXMCPData readFile:textPath options:@{@"tail": @YES, @"offset": @0} error:&error];
        Check(!page && error.length, @"Conflicting byte cursors must fail");

        NSString *dbPath = [directory stringByAppendingPathComponent:@"jsb.sqlite"];
        sqlite3 *writer = NULL; Check(sqlite3_open(dbPath.UTF8String, &writer) == SQLITE_OK, @"Fixture database open failed");
        int status = sqlite3_exec(writer, "PRAGMA journal_mode=WAL; CREATE TABLE storage(key TEXT PRIMARY KEY,value BLOB,score REAL); INSERT INTO storage VALUES('alpha','中文',1.25),('beta',X'0896011204deadbeef',2),('empty',X'',NULL),('user''input','quoted',3);", NULL, NULL, NULL);
        Check(status == SQLITE_OK, @"Fixture WAL setup failed");
        sqlite3_exec(writer, "INSERT INTO storage VALUES('wal-latest','visible',4)", NULL, NULL, NULL);
        error = nil;
        NSDictionary *query = [FLEXMCPData querySQLite:dbPath options:@{@"sql": @"SELECT value FROM storage WHERE key=?", @"parameters": @[@"wal-latest"]} error:&error];
        Check([query[@"rows"][0][0] isEqual:@"visible"], @"Read-only query missed committed WAL data");
        query = [FLEXMCPData querySQLite:dbPath options:@{@"sql": @"SELECT value FROM storage WHERE key=?", @"parameters": @[@"user'input"]} error:&error];
        Check([query[@"rows"][0][0] isEqual:@"quoted"], @"SQL parameter binding failed");
        query = [FLEXMCPData querySQLite:dbPath options:@{@"sql": @"SELECT value FROM storage WHERE key='beta'"} error:&error];
        NSDictionary *blob = query[@"rows"][0][0];
        Check([[[NSData alloc] initWithBase64EncodedString:blob[@"base64"] options:0] isEqual:packet], @"SQLite BLOB bytes were lost");
        query = [FLEXMCPData querySQLite:dbPath options:@{@"sql": @"SELECT key,score FROM storage ORDER BY key", @"offset": @1, @"limit": @2} error:&error];
        Check([query[@"rows"] count] == 2 && [query[@"next_offset"] intValue] == 3 && [query[@"has_more"] boolValue], @"Row pagination failed");
        query = [FLEXMCPData querySQLite:dbPath options:@{@"sql": @"PRAGMA table_info(storage)"} error:&error];
        Check([query[@"rows"] count] == 3, @"Read-only schema inspection failed");
        query = [FLEXMCPData querySQLite:dbPath options:@{@"sql": @"SELECT typeof(?),length(?),typeof(?),length(?)", @"parameters": @[@"", @"", @{@"base64": @""}, @{@"base64": @""}]} error:&error];
        Check([query[@"rows"][0] isEqual:@[@"text", @0, @"blob", @0]], @"Empty strings/BLOBs became NULL");
        query = [FLEXMCPData querySQLite:dbPath options:@{@"sql": @"SELECT ? AS a, ? AS b", @"parameters": @[@(LLONG_MAX), NSNull.null]} error:&error];
        Check([query[@"rows"][0][0] longLongValue] == LLONG_MAX && query[@"rows"][0][1] == NSNull.null, @"SQLite integer/NULL types changed");
        query = [FLEXMCPData querySQLite:dbPath options:@{@"sql": @"SELECT 1; -- trailing comment"} error:&error];
        Check([query[@"rows"][0][0] intValue] == 1, @"A trailing comment must be accepted");
        for (NSString *sql in @[@"UPDATE storage SET value='changed'", @"DELETE FROM storage", @"DROP TABLE storage", @"PRAGMA user_version=7", @"ATTACH ':memory:' AS other", @"SELECT load_extension('invalid')", @"SELECT 1; SELECT 2"]) {
            error = nil; query = [FLEXMCPData querySQLite:dbPath options:@{@"sql": sql} error:&error];
            Check(!query && error.length, @"Write/attachment/multiple statement was accepted");
        }
        query = [FLEXMCPData querySQLite:dbPath options:@{@"sql": @"SELECT value FROM storage WHERE key='alpha'"} error:&error];
        Check([query[@"rows"][0][0] isEqual:@"中文"], @"Read-only query changed database content");
        query = [FLEXMCPData querySQLite:dbPath options:@{@"sql": @"SELECT zeroblob(70000)"} error:&error];
        blob = query[@"rows"][0][0];
        Check([blob[@"truncated"] boolValue] && [blob[@"totalBytes"] intValue] == 70000 && [blob[@"bytesRead"] intValue] == 65536, @"Large-cell truncation is not explicit");
        query = [FLEXMCPData querySQLite:dbPath options:@{@"sql": @"WITH RECURSIVE n(x) AS (VALUES(1) UNION ALL SELECT x+1 FROM n WHERE x<10) SELECT x,zeroblob(65536) FROM n ORDER BY x"} error:&error];
        Check([query[@"rows"] count] > 0 && [query[@"rows"] count] < 10 && [query[@"has_more"] boolValue], @"Result byte budget did not paginate");
        error = nil;
        query = [FLEXMCPData querySQLite:dbPath options:@{@"sql": @"WITH RECURSIVE n(x) AS (VALUES(1) UNION ALL SELECT x+1 FROM n) SELECT sum(x) FROM n"} error:&error];
        Check(!query && [error containsString:@"0.5"], @"Unbounded SQL computation was not interrupted");
        sqlite3_close(writer);
        printf("Binary/file/SQLite reader: %lu checks passed\n", (unsigned long)checks);
    }
}
