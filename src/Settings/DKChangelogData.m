//
//  DKChangelogData.m
//  DYveil 1.0 版本信息卡片内置发布说明。
//

#import "DKChangelogData.h"

NSArray<NSArray<NSString *> *> *DKChangelogEntries(void) {
    static NSArray<NSArray<NSString *> *> *entries;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        entries = @[
            @[ @"1.0",
               @"# 界面与外观\n• DYveil 设置中心：顶部 DYveil 标题、内联搜索、卡片分组与线性图标，支持浅色 / 深色外观。\n• 顶栏磨砂：随滚动淡入的系统薄磨砂，内容自然透出。\n• 个性化界面：INS 风播放页与个人主页、液态玻璃与透明度调节、底栏与 Dock、消息页壁纸与玻璃卡片。\n# 播放与精简\n• 播放体验：清屏播放、自动连播、直播停留、自动跳过广告章节、倍速与画质选择。\n• 内容净化：内容过滤、智能纯净、搜索页 / 聊天页 / 侧边栏精简，隐藏顶部频道指示线。\n• 交互优化：点赞 / 收藏 / 关注二次确认，互动按钮图标自定义（默认抖音原生），长按菜单与分享面板玻璃。\n# 工具与增强\n• 直播信息胶囊、媒体保存、聊天时间标签、主页发布时间与地区、消息页美化。\n• 缓存管理、设置备份与恢复、复制视频信息 / 作品数据、评论与弹幕增强。\n# 适配与修复\n• 适配抖音 41.5，支持 iOS 14+（arm64 / arm64e，rootful / rootless / roothide）。\n• 修复开屏卡顿闪退、侧边栏隐藏留白、聊天背景过暗、图文快速滑动进度条偏移、胶囊通知文字居中等问题。" ],
        ];
    });
    return entries;
}
