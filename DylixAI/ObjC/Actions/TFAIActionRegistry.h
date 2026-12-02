// TFAIActionRegistry.h — Dylix 重写版补救头文件（原版 a5564965 没有此文件）。
//
// 原版只有 App/AI/Actions/TFAIActionRegistry.m（定义 TFAIActionValidate /
// TFAIActionExecute / TFAIActionSchemas / TFAIActionCatalog），没有对应的
// .h；声明在 App/AI/Actions/TFAIAppActions.h（已原样拷入
// DylixAI/ObjC/Actions/TFAIAppActions.h）。DylixObjCToolBackend.swift 的
// 编译依赖注释写的是 App/AI/Actions/TFAIActionRegistry.h，因此补这一个
// 最小头文件，只声明后端实际用到的两个符号；签名逐字抄自
// TFAIAppActions.h:3-4。其余声明（TFAIActionSchemas / TFAIActionCatalog）
// 仍在 TFAIAppActions.h，不在此重复声明，避免两份声明 drift。

#import "../AIContracts.h"

BOOL TFAIActionValidate(NSDictionary *args, BOOL *write, NSError **error);
void TFAIActionExecute(NSDictionary *args, NSString *root, NSString *project, NSString *session, TFAIResult completion);
