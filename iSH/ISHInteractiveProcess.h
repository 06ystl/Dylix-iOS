//
//  ISHInteractiveProcess.h
//  DylixApp
//
//  v2.1 unified terminal: low-level interactive guest process on the ONE
//  live iSH kernel (the base app's kernel — the same one ISHShellExecutor
//  and ISHTerminalView run on).
//
//  Two modes:
//   - PTY mode: the process's stdio is a real kernel tty (custom tty_driver
//     + pty_open_fake, the mechanism the retired DYLIX_HAS_ISH runtime used
//     against this same Vendor/iSH kernel). Guest output is pushed to the
//     output handler from the tty write op; input goes through tty_input
//     (line discipline applies: Ctrl-C generates SIGINT, echo/canonical
//     modes behave like a terminal); resize goes through tty_set_winsize.
//   - Raw mode: stdio is three host pipes wrapped as realfs fds (the
//     ISHShellExecutor spawn pattern), stdin kept open for incremental
//     writes. Used for MCP stdio servers, which need separate out/err.
//
//  Coexistence with the base terminal view: this class never touches
//  ISHKernel.outputCallback / executeCommand: / sendInput: (the console
//  tty's single-slot machinery). PTY processes get their own tty numbers
//  from the kernel's pty pool; raw processes get their own pipes. The only
//  shared kernel state is the one booted kernel + task table, and process
//  teardown is per-pgid (ISHShellExecutor killProcessGroup:), so a PTY-table
//  process can neither steal the console's output nor kill its shell.
//
//  Listener attribution: +setListenerHandler: installs the kernel's
//  dylix_listener_hook (Vendor/iSH fs/sock.c). The hook fires with the
//  listening task's fs_context; callers stamp each process with a unique
//  per-process fs_context token (see DylixFsRouter) so ports attribute to
//  exact processes.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// chunk: raw guest output bytes (not NUL-terminated, may split UTF-8
/// sequences — decode incrementally, e.g. via
/// +[ISHShellExecutor decodeShellOutputFromPending:isFinal:]).
/// isStderr is only ever YES in raw mode (PTY mode merges into the tty).
typedef void (^ISHInteractiveOutputHandler)(NSData *chunk, BOOL isStderr);
/// exitCode: shell-style code decoded with +[ISHShellExecutor decodeWaitStatus:].
typedef void (^ISHInteractiveExitHandler)(int exitCode);
/// fsContext: the listening task's fs_context token; fd: guest socket's
/// real fd; port: host byte order; active: YES on listen, NO on close.
typedef void (^ISHInteractiveListenerHandler)(uint64_t fsContext, int fd, unsigned port, BOOL active);

@interface ISHInteractiveProcess : NSObject

@property (nonatomic, readonly) int guestPid;
@property (nonatomic, readonly) uint64_t fsContext;
@property (nonatomic, readonly, getter=isPTY) BOOL pty;
@property (nonatomic, readonly, getter=isExited) BOOL exited;

/// Installs the kernel listener hook exactly once. The handler is invoked
/// from guest task threads — it must be thread-safe and fast.
+ (void)setListenerHandler:(ISHInteractiveListenerHandler)handler;

/// Spawn with a real PTY as stdio. cwd is a guest absolute path (may be
/// nil). columns/rows seed the tty winsize. Returns nil + error when the
/// kernel is not booted or the spawn fails.
+ (nullable instancetype)startPTYWithExecutable:(NSString *)executable
                                      arguments:(NSArray<NSString *> *)arguments
                                    environment:(NSDictionary<NSString *, NSString *> *)environment
                                            cwd:(nullable NSString *)cwd
                                      fsContext:(uint64_t)fsContext
                                        columns:(uint16_t)columns
                                           rows:(uint16_t)rows
                                         output:(ISHInteractiveOutputHandler)output
                                           exit:(ISHInteractiveExitHandler)exitHandler
                                          error:(NSError **)error;

/// Spawn with pipe stdio (stdin kept open). Same failure contract.
+ (nullable instancetype)startRawWithExecutable:(NSString *)executable
                                      arguments:(NSArray<NSString *> *)arguments
                                    environment:(NSDictionary<NSString *, NSString *> *)environment
                                            cwd:(nullable NSString *)cwd
                                      fsContext:(uint64_t)fsContext
                                         output:(ISHInteractiveOutputHandler)output
                                           exit:(ISHInteractiveExitHandler)exitHandler
                                          error:(NSError **)error;

/// Feed input. PTY: through the tty line discipline. Raw: into the stdin
/// pipe (serialized, partial-write safe). Returns NO once input is closed
/// or the process has exited.
- (void)deliverOutput:(NSData *)data isStderr:(BOOL)isStderr;

- (BOOL)writeData:(NSData *)data;

/// Raw mode: close the stdin pipe (EOF for the guest). PTY mode: no-op
/// (a tty has no EOF; stop the process instead).
- (void)closeInput;

/// PTY mode: tty_set_winsize. Raw mode: recorded only (pipes have no tty).
- (void)resizeColumns:(uint16_t)columns rows:(uint16_t)rows;

/// SIGTERM→SIGKILL sweep of the process group (refuses pid ≤ 1), via
/// ISHShellExecutor. The exit handler still fires afterwards.
- (void)terminate;

/// terminate + a SIGKILL sweep of every guest task carrying this
/// process's fs_context — the retired runtime's kill semantics, which
/// also reach children that escaped the process group (setsid). ONLY
/// safe when the fs_context is unique to this process (the PTY session
/// table's per-process sub-contexts); never use it for a process spawned
/// with a shared session context.
- (void)terminateAll;

@end

NS_ASSUME_NONNULL_END
