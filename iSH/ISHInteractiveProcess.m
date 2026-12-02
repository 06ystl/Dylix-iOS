//
//  ISHInteractiveProcess.m
//  DylixApp
//
//  See the header for the design. The spawn sequence mirrors
//  ISHShellExecutor (become_new_init_child → stamp fs_context → install
//  stdio fds → do_execve → task_start → restore current); the PTY stdio
//  installation mirrors the retired DYLIX_HAS_ISH runtime's tty driver
//  against this same Vendor/iSH kernel (pty_open_fake + create_stdio).
//

#import "ISHInteractiveProcess.h"
#import "ISHKernel.h"
#import "ISHShellExecutor.h"

#include <poll.h>
#include <unistd.h>
#include "ish/kernel/init.h"
#include "ish/kernel/calls.h"
#include "ish/kernel/task.h"
#include "ish/kernel/signal.h"
#include "ish/kernel/fs.h"
#include "ish/fs/tty.h"
#include "ish/fs/real.h"
#include "ish/fs/devices.h"
#include "ish/fs/fd.h"

static NSString *const ISHInteractiveProcessErrorDomain = @"ISHInteractiveProcess";

#pragma mark - Listener hook

extern void (*dylix_listener_hook)(uint64_t, int, unsigned, bool);

static ISHInteractiveListenerHandler ISHListenerHandler = nil;

static void ISHInteractiveListenerTrampoline(uint64_t context, int fd, unsigned port, bool active) {
    ISHInteractiveListenerHandler handler = ISHListenerHandler;
    if (handler) handler(context, fd, port, active ? YES : NO);
}

#pragma mark - PTY driver

// One shared driver for every interactive process (pty_open_fake points
// the driver's ttys array at the kernel pty pool). The write op looks the
// owning process up by tty number.
static NSMutableDictionary<NSNumber *, ISHInteractiveProcess *> *ISHPTYProcesses(void) {
    static NSMutableDictionary *registry;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ registry = [NSMutableDictionary dictionary]; });
    return registry;
}
static NSLock *ISHPTYRegistryLock(void) {
    static NSLock *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [[NSLock alloc] init]; });
    return lock;
}

static int ISHInteractivePTYInit(struct tty *tty) { (void)tty; return 0; }

static int ISHInteractivePTYWrite(struct tty *tty, const void *buf, size_t len, bool blocking) {
    (void)blocking;
    if (!buf || len == 0) return 0;
    NSData *data = [NSData dataWithBytes:buf length:len];
    ISHInteractiveProcess *process;
    [ISHPTYRegistryLock() lock];
    process = ISHPTYProcesses()[@(tty->num)];
    [ISHPTYRegistryLock() unlock];
    [process deliverOutput:data isStderr:NO];
    return (int)len;
}

static void ISHInteractivePTYCleanup(struct tty *tty) { (void)tty; }

static const struct tty_driver_ops ISHInteractivePTYOps = {
    .init = ISHInteractivePTYInit,
    .write = ISHInteractivePTYWrite,
    .cleanup = ISHInteractivePTYCleanup,
};
static struct tty *ISHInteractivePTYTtys[256];
static struct tty_driver ISHInteractivePTYDriver = {
    .ops = &ISHInteractivePTYOps,
    .major = TTY_PSEUDO_SLAVE_MAJOR,
    .ttys = ISHInteractivePTYTtys,
    .limit = 256,
};

#pragma mark - ISHInteractiveProcess

@interface ISHInteractiveProcess ()
@property (nonatomic, readwrite) int guestPid;
@property (nonatomic, readwrite) uint64_t fsContext;
@property (nonatomic, readwrite, getter=isPTY) BOOL pty;
@property (nonatomic, readwrite, getter=isExited) BOOL exited;
@property (nonatomic, copy) ISHInteractiveOutputHandler outputHandler;
@property (nonatomic, copy) ISHInteractiveExitHandler exitHandler;
@property (nonatomic) dispatch_queue_t queue; // serial: writes + finish
@property (nonatomic) BOOL finishFired;
@property (nonatomic) int stdinWriteFD;   // raw mode host end, -1 when closed
@property (nonatomic) int stdoutReadFD;   // raw mode host end
@property (nonatomic) int stderrReadFD;   // raw mode host end
@property (nonatomic) BOOL drainDeadlinePassed;
- (void)deliverOutput:(NSData *)data isStderr:(BOOL)isStderr;
@property (nonatomic) BOOL exitSeen;
@property (nonatomic) int exitCode;
@end

@implementation ISHInteractiveProcess {
    struct tty *_tty; // PTY mode only; released in finish
}

+ (void)setListenerHandler:(ISHInteractiveListenerHandler)handler {
    @synchronized(self) {
        ISHListenerHandler = [handler copy];
        dylix_listener_hook = ISHInteractiveListenerTrampoline;
    }
}

#pragma mark Spawn helpers

+ (NSError *)errorWithCode:(NSInteger)code message:(NSString *)message {
    return [NSError errorWithDomain:ISHInteractiveProcessErrorDomain code:code
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

/// argv/envp as NUL-separated buffers, the do_execve format ISHShellExecutor
/// uses. Environment = the executor's defaults, then caller entries.
+ (void)buildArgv:(NSArray<NSString *> *)arguments
      environment:(NSDictionary<NSString *, NSString *> *)environment
            argvData:(NSData **)argvData envpData:(NSData **)envpData {
    NSMutableData *argv = [NSMutableData data];
    for (NSString *arg in arguments) {
        [argv appendData:[arg dataUsingEncoding:NSUTF8StringEncoding]];
        [argv appendBytes:"\0" length:1];
    }
    [argv appendBytes:"\0" length:1];

    NSMutableArray<NSString *> *entries = [NSMutableArray arrayWithObjects:
        @"TERM=xterm-256color",
        @"HOME=/root",
        @"PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
        @"LANG=C.UTF-8",
        @"ENV=/etc/profile",
        @"BROWSER=/usr/local/bin/minis-open",
        nil];
    NSString *tz = [NSTimeZone localTimeZone].name;
    if (tz.length) [entries addObject:[NSString stringWithFormat:@"TZ=%@", tz]];
    for (NSString *key in environment) {
        [entries addObject:[NSString stringWithFormat:@"%@=%@", key, environment[key]]];
    }
    NSMutableData *envp = [NSMutableData data];
    for (NSString *entry in entries) {
        [envp appendData:[entry dataUsingEncoding:NSUTF8StringEncoding]];
        [envp appendBytes:"\0" length:1];
    }
    [envp appendBytes:"\0" length:1];
    *argvData = argv;
    *envpData = envp;
}

/// Common spawn tail: stamp context, chdir, exec, start, restore current.
/// stdioInstalled is called with `current` == the new task, before exec.
+ (instancetype)spawnWithExecutable:(NSString *)executable
                          arguments:(NSArray<NSString *> *)arguments
                        environment:(NSDictionary<NSString *, NSString *> *)environment
                                cwd:(NSString *)cwd
                          fsContext:(uint64_t)fsContext
                                pty:(BOOL)pty
                     stdioInstalled:(BOOL (^)(void))stdioInstalled
                             output:(ISHInteractiveOutputHandler)output
                               exit:(ISHInteractiveExitHandler)exitHandler
                              error:(NSError **)error {
    if (!ISHKernel.shared.isBooted) {
        if (error) *error = [self errorWithCode:1 message:@"Linux 内核尚未启动"];
        return nil;
    }
    ISHInteractiveProcess *process = [[self alloc] init];
    process.fsContext = fsContext;
    process.pty = pty;
    process.outputHandler = output;
    process.exitHandler = exitHandler;
    process.queue = dispatch_queue_create("com.dylix.interactive-process", DISPATCH_QUEUE_SERIAL);
    process.stdinWriteFD = -1;
    process.stdoutReadFD = -1;
    process.stderrReadFD = -1;

    struct task *savedCurrent = current;
    int child = become_new_init_child();
    if (child < 0) {
        if (error) *error = [self errorWithCode:2 message:@"无法创建 Linux 进程"];
        return nil;
    }
    process.guestPid = current->pid;
    // Observe before task_start so even an instantly-exiting process is seen.
    [[NSNotificationCenter defaultCenter] addObserver:process
                                             selector:@selector(processExited:)
                                                 name:ISHProcessExitedNotification
                                               object:nil];
    current->group->fs_context = fsContext;
    if (cwd.length) {
        struct fd *pwd = generic_open(cwd.UTF8String, O_RDONLY_, 0);
        if (!IS_ERR(pwd)) fs_chdir(current->fs, pwd);
    }
    BOOL stdioOK = stdioInstalled ? stdioInstalled() : YES;
    NSData *argvData, *envpData;
    [self buildArgv:arguments environment:environment argvData:&argvData envpData:&envpData];
    int execResult = -1;
    if (stdioOK) {
        execResult = do_execve(executable.UTF8String, arguments.count,
                               (const char *)argvData.bytes, (const char *)envpData.bytes);
    }
    if (execResult < 0) {
        // Mirror the retired runtime: close the stdio fds and let the task
        // die so nothing leaks; the spawn itself reports failure.
        if (current->files) {
            for (int i = 0; i < 3; i++) {
                if (current->files->files[i]) {
                    fd_close(current->files->files[i]);
                    current->files->files[i] = NULL;
                }
            }
        }
        task_start(current);
        current = savedCurrent;
        if (error) *error = [self errorWithCode:3
            message:[NSString stringWithFormat:@"无法启动 %@（错误 %d）", executable, execResult]];
        return nil;
    }
    task_start(current);
    current = savedCurrent;
    return process;
}

#pragma mark PTY spawn

+ (instancetype)startPTYWithExecutable:(NSString *)executable
                             arguments:(NSArray<NSString *> *)arguments
                           environment:(NSDictionary<NSString *, NSString *> *)environment
                                   cwd:(NSString *)cwd
                             fsContext:(uint64_t)fsContext
                               columns:(uint16_t)columns
                                  rows:(uint16_t)rows
                                output:(ISHInteractiveOutputHandler)output
                                  exit:(ISHInteractiveExitHandler)exitHandler
                                 error:(NSError **)error {
    __block struct tty *tty = NULL;
    ISHInteractiveProcess *process = [self spawnWithExecutable:executable
                                                     arguments:arguments
                                                   environment:environment
                                                           cwd:cwd
                                                     fsContext:fsContext
                                                           pty:YES
                                                stdioInstalled:^BOOL{
        tty = pty_open_fake(&ISHInteractivePTYDriver);
        if (IS_ERR(tty)) return NO;
        struct winsize_ size = { .row = rows ?: 24, .col = columns ?: 80 };
        tty_set_winsize(tty, size);
        return create_stdio("", TTY_PSEUDO_SLAVE_MAJOR, tty->num) >= 0;
    } output:output exit:exitHandler error:error];
    if (!process) {
        if (tty && !IS_ERR(tty)) {
            lock(&ttys_lock);
            tty_release(tty);
            unlock(&ttys_lock);
        }
        return nil;
    }
    process->_tty = tty;
    [ISHPTYRegistryLock() lock];
    ISHPTYProcesses()[@(tty->num)] = process;
    [ISHPTYRegistryLock() unlock];
    return process;
}

#pragma mark Raw spawn

+ (instancetype)startRawWithExecutable:(NSString *)executable
                             arguments:(NSArray<NSString *> *)arguments
                           environment:(NSDictionary<NSString *, NSString *> *)environment
                                   cwd:(NSString *)cwd
                             fsContext:(uint64_t)fsContext
                                output:(ISHInteractiveOutputHandler)output
                                  exit:(ISHInteractiveExitHandler)exitHandler
                                 error:(NSError **)error {
    int stdinPipe[2] = {-1, -1}, stdoutPipe[2] = {-1, -1}, stderrPipe[2] = {-1, -1};
    if (pipe(stdinPipe) != 0 || pipe(stdoutPipe) != 0 || pipe(stderrPipe) != 0) {
        int *all[3] = {stdinPipe, stdoutPipe, stderrPipe};
        for (int i = 0; i < 3; i++) {
            if (all[i][0] >= 0) close(all[i][0]);
            if (all[i][1] >= 0) close(all[i][1]);
        }
        if (error) *error = [self errorWithCode:4 message:@"无法创建 stdio 管道"];
        return nil;
    }
    int stdinReadFD = stdinPipe[0];
    int stdoutWriteFD = stdoutPipe[1];
    int stderrWriteFD = stderrPipe[1];
    ISHInteractiveProcess *process = [self spawnWithExecutable:executable
                                                     arguments:arguments
                                                   environment:environment
                                                           cwd:cwd
                                                     fsContext:fsContext
                                                           pty:NO
                                                stdioInstalled:^BOOL{
        struct fd *inFd = adhoc_fd_create(&realfs_fdops);
        struct fd *outFd = adhoc_fd_create(&realfs_fdops);
        struct fd *errFd = adhoc_fd_create(&realfs_fdops);
        if (!inFd || !outFd || !errFd) return NO;
        inFd->real_fd = dup(stdinReadFD);
        outFd->real_fd = dup(stdoutWriteFD);
        errFd->real_fd = dup(stderrWriteFD);
        current->files->files[0] = inFd;
        current->files->files[1] = outFd;
        current->files->files[2] = errFd;
        return YES;
    } output:output exit:exitHandler error:error];
    // The guest holds dup'd ends; close the host's guest-side ends either way.
    close(stdinPipe[0]);
    close(stdoutPipe[1]);
    close(stderrPipe[1]);
    if (!process) {
        close(stdinPipe[1]);
        close(stdoutPipe[0]);
        close(stderrPipe[0]);
        return nil;
    }
    process.stdinWriteFD = stdinPipe[1];
    process.stdoutReadFD = stdoutPipe[0];
    process.stderrReadFD = stderrPipe[0];
    [process startReaderForFD:stdoutPipe[0] isStderr:NO];
    [process startReaderForFD:stderrPipe[0] isStderr:YES];
    return process;
}

- (void)startReaderForFD:(int)fd isStderr:(BOOL)isStderr {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        char buffer[16384];
        for (;;) {
            struct pollfd pfd = { .fd = fd, .events = POLLIN };
            int ready = poll(&pfd, 1, 500);
            if (ready < 0) {
                if (errno == EINTR) continue;
                break;
            }
            if (ready == 0) {
                if (self.exited) break;
                continue;
            }
            if (pfd.revents & POLLIN) {
                ssize_t count = read(fd, buffer, sizeof(buffer));
                if (count > 0) {
                    [self deliverOutput:[NSData dataWithBytes:buffer length:(NSUInteger)count]
                               isStderr:isStderr];
                    continue;
                }
                if (count == 0) break; // EOF
                if (errno == EINTR) continue;
                break;
            }
            if (pfd.revents & (POLLHUP | POLLERR)) {
                // Drain what remains, then finish.
                ssize_t count;
                while ((count = read(fd, buffer, sizeof(buffer))) > 0) {
                    [self deliverOutput:[NSData dataWithBytes:buffer length:(NSUInteger)count]
                               isStderr:isStderr];
                }
                break;
            }
        }
        dispatch_async(self.queue, ^{
            if (isStderr) self.stderrReadFD = -2; else self.stdoutReadFD = -2;
            close(fd);
            [self maybeFinish];
        });
    });
}

#pragma mark Output / exit

- (void)deliverOutput:(NSData *)data isStderr:(BOOL)isStderr {
    if (data.length == 0) return;
    ISHInteractiveOutputHandler handler = self.outputHandler;
    if (handler) handler(data, isStderr);
}

- (void)processExited:(NSNotification *)note {
    int pid = [note.userInfo[@"pid"] intValue];
    if (pid != self.guestPid || self.exitSeen) return;
    self.exitSeen = YES;
    self.exited = YES;
    self.exitCode = [ISHShellExecutor decodeWaitStatus:[note.userInfo[@"code"] intValue]];
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:ISHProcessExitedNotification
                                                  object:nil];
    if (self.pty) {
        // The tty write op pushes output synchronously from guest threads;
        // give the last writes a short drain window before finishing.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)),
                       self.queue, ^{ [self maybeFinish]; });
    } else {
        // Readers finish on EOF; don't wait forever if a grandchild keeps
        // a pipe end open — the deadline block forces the finish.
        dispatch_async(self.queue, ^{ [self maybeFinish]; });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                       self.queue, ^{
            self.drainDeadlinePassed = YES;
            [self maybeFinish];
        });
    }
}

- (void)maybeFinish {
    if (self.finishFired || !self.exitSeen) return;
    if (!self.pty && !self.drainDeadlinePassed &&
        !(self.stdoutReadFD == -2 && self.stderrReadFD == -2)) {
        return; // still draining; reader completion or the deadline re-enters
    }
    self.finishFired = YES;
    if (self.pty && _tty) {
        [ISHPTYRegistryLock() lock];
        [ISHPTYProcesses() removeObjectForKey:@(_tty->num)];
        [ISHPTYRegistryLock() unlock];
        lock(&ttys_lock);
        tty_release(_tty);
        unlock(&ttys_lock);
        _tty = NULL;
    }
    if (self.stdinWriteFD >= 0) {
        close(self.stdinWriteFD);
        self.stdinWriteFD = -1;
    }
    ISHInteractiveExitHandler handler = self.exitHandler;
    int code = self.exitCode;
    if (handler) handler(code);
}

#pragma mark Input / control

- (BOOL)writeData:(NSData *)data {
    if (self.exited || data.length == 0) return NO;
    if (self.pty) {
        struct tty *tty = _tty;
        if (!tty) return NO;
        return tty_input(tty, (const char *)data.bytes, data.length, false) >= 0;
    }
    int fd = self.stdinWriteFD;
    if (fd < 0) return NO;
    __block BOOL ok = YES;
    dispatch_sync(self.queue, ^{
        const uint8_t *bytes = data.bytes;
        NSUInteger remaining = data.length;
        while (remaining > 0) {
            ssize_t written = write(fd, bytes, remaining);
            if (written < 0) {
                if (errno == EINTR) continue;
                ok = NO;
                break;
            }
            bytes += written;
            remaining -= (NSUInteger)written;
        }
    });
    return ok;
}

- (void)closeInput {
    if (self.pty) return;
    dispatch_async(self.queue, ^{
        if (self.stdinWriteFD >= 0) {
            close(self.stdinWriteFD);
            self.stdinWriteFD = -1;
        }
    });
}

- (void)resizeColumns:(uint16_t)columns rows:(uint16_t)rows {
    if (self.pty && _tty) {
        struct winsize_ size = { .row = rows, .col = columns };
        tty_set_winsize(_tty, size);
    }
}

- (void)terminate {
    if (self.guestPid > 1 && !self.exited) {
        [ISHShellExecutor killProcessGroup:self.guestPid];
    }
}

- (void)terminateAll {
    [self terminate];
    if (self.fsContext == 0 || self.exited) return;
    uint64_t context = self.fsContext;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        lock(&pids_lock);
        for (int pid = 2; pid < MAX_PID; pid++) {
            struct task *task = pid_get_task(pid);
            if (task && task->group && task->group->fs_context == context) {
                send_signal(task, SIGKILL_, SIGINFO_NIL);
            }
        }
        unlock(&pids_lock);
    });
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if (_tty) {
        [ISHPTYRegistryLock() lock];
        [ISHPTYProcesses() removeObjectForKey:@(_tty->num)];
        [ISHPTYRegistryLock() unlock];
        lock(&ttys_lock);
        tty_release(_tty);
        unlock(&ttys_lock);
        _tty = NULL;
    }
    if (_stdinWriteFD >= 0) close(_stdinWriteFD);
}

@end
