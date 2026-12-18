# test2：Instagram 播放页

基线：main（ins18）。功能面参考 DYins 的 DIIns 播放页模块逐项复刻，
实现代码全部本项目自写（DKInsPlayback.h/.m + DKInsPlaybackHooks.xm），
未复制反编译代码，未沿用其类名与结构。分享/更多面板、底栏、顶栏保持原生。

开关：「Instagram 风格」页 →「Instagram 播放页」分区。仅「Instagram风」下生效，
子开关默认开启（反转存储），切回「原生」或关闭播放页即撤下覆盖层并还原原生显隐。

## 参考功能 → 实现方式

| 参考模块 | 功能 | 本实现 |
|---|---|---|
| DIInsFeedUI | 右侧线框互动栏 | 自绘线框图标栏（点赞/评论/转发/分享/收藏），计数读原生行并规范化，动作转发原生行/桥接 |
| DIInsFeedUI | 每键独立显隐 | 复用既有 Btn* 开关 + 新增转发/音乐封面开关 |
| DIInsFeedUI | 更多与音乐封面交替 | 底部同一槽位约 2 秒交叉淡入淡出，槽位高度恒定 |
| DIInsFeedUI | 右侧栏微调 | 缩放/间距/横移/不透明度四滑杆；底边锚定原生右侧栈底边，不上移 |
| DIInsFeedUI | 作者信息区 | 左下头像+昵称+关注+可展开文案+音乐行+日期，数据走 RuntimeBridge 快照 |
| DIInsBottomBlur | 底部模糊遮罩 | 渐变遮罩的暗色模糊层（默认关） |
| DIInsPlaybackToggle | 中央播放/暂停指示 | 自绘玻璃圆指示，挂原生暂停图标动画入口 |
| DIInsLikeAnim | 双击红心/收藏动画/隐藏原生特效 | 自绘渐变红心+星点微爆；收藏提示；可抑制原生点赞动画 |
| DIInsProgressAndSpeed | 细线进度条常显/倍速玻璃 | 进度条轨道细线化+强制常显；倍速提示深色玻璃胶囊 |
| DIInsCommentSheet | 评论区 sheet 形态 | 顶部圆角 + 把手（内容与输入栏原生） |
| DIInsLongPressUI | 长按面板形态 | 顶部圆角 + 把手（菜单内容原生） |
| DIInsTopDropMenu | 顶部提示条 | 玻璃胶囊化 |
| DIInsQuickPanel | 清屏 | 双指点按切换 + 设置开关，隐藏作者区/右侧栏/遮罩并还原原生 |
| DIInsStoryAndLiveRing | 头像渐变环 | 作者头像 IG 渐变环 |

## 未实现（及原因）

- DIInsEnhancedMore 增强更多面板：用户定版分享/更多用抖音原生，不做。
- DIInsTabBar / HomeFeedUI / ProfileUI：底栏为用户自研实现不动；主页已在 main；
  首页信息流不在播放页范围。
- IG 评论区重写（DIInsIGCommentSheet 等）：评论数据/发送链路无可靠原生桥接，
  只做 sheet 形态，内容保持原生，避免假功能。
- 转发编辑器/想法气泡/便签编辑（RepostComposer/ThoughtBubble/NoteComposer）：
  无对应原生接口，转发走原生推荐给朋友 + 自绘 toast。
- AI 解析卡片（CustomParseCard）：依赖外部解析服务，不做。
- 直播 HUD（LiveInfoHUD/LiveRightStackHUD）：直播页不在本分支范围；
  右侧栏间距微调已覆盖其播放页等价需求。
- 循环字幕（CyclingSubtitle）：无字幕数据源，文案区支持展开替代。
