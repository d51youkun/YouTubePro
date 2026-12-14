#import <Foundation/Foundation.h>
#if __has_include(<roothide.h>)
#import <roothide.h>
#else
#define jbroot(path) (path)
#endif

NS_ASSUME_NONNULL_BEGIN

@interface NSBundle (YTLite)

@property (class, nonatomic, readonly) NSBundle *ytl_defaultBundle;

@end

NS_ASSUME_NONNULL_END
