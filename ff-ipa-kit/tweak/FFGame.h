#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

void FFGameSetLocationEnabled(BOOL enabled);
void FFGameSetHeadshotEnabled(BOOL enabled);
BOOL FFGameLocationEnabled(void);
BOOL FFGameHeadshotEnabled(void);

/* Completion runs on a background queue; hop to the main queue before touching UIKit. */
void FFGameDumpIl2Cpp(NSString *path, void (^ _Nullable completion)(BOOL ok, NSString *summary));

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
