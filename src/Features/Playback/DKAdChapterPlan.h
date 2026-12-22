// 参考 DY778 DY778AdChapterPlan.h（MIT）移植。
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface DKAdChapterRange : NSObject
@property (nonatomic) double start;
@property (nonatomic) double end;
@property (nonatomic) NSUInteger chapterCount;
@end

/// 根据章节列表与广告章节下标计算需要跳过的连续广告区间（单位秒）。
FOUNDATION_EXPORT NSArray<DKAdChapterRange *> *DKAdChapterBuildRanges(NSArray *chapters,
                                                                      NSArray *adIndices,
                                                                      double duration);
FOUNDATION_EXPORT DKAdChapterRange * _Nullable DKAdChapterRangeAtTime(NSArray<DKAdChapterRange *> *ranges,
                                                                      double time);

NS_ASSUME_NONNULL_END
