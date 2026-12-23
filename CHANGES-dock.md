## 0.7.7-ins7probe（2026-12-16）：更多菜单探针版（只记录，不拦截）

- 背景：自绘更多菜单功能从未真机生效（ins5 手势取消触摸、ins6 转发路径为推测、首次打开原生菜单闪一帧）。用户同意先探针摸清原生菜单真实结构，再按实证重写。
- 新增 `DKInsMoreMenuProbe.h/.m`：他人主页「···」原生菜单呈现时（present / DUXContentSheet willAppear·didAppear·layout / DUXPopover 多入口，菜单文字命中 >=3 项才认）只读记录——呈现路径（presenter/presented 类名）、响应链 VC、视图树（类名/frame/alpha/hidden/interact，深度<=12、节点<=600）、每个可点击元素（UIControl 的 allTargets/actions、collection/table cell 的 indexPath 与 delegate/dataSource 类名、tap 手势 target/action、禁用态）、顶部抖音号标签（值打码只留后 2 位）、时间戳与版本号。同一 root 同一入口只记一次，多入口追加成一份日志；存内存 + NSUserDefaults 最近一份，不写文件。
- 本版绝不隐藏原生 sheet、绝不覆盖自绘菜单、绝不拦截点击，原生菜单完全照常可用；自绘菜单代码保留但本版禁用（探针短路返回）。INS 主页关时探针不工作，零副作用。
- 设置页 Instagram 主页节新增「复制菜单探针日志」动作项：点按复制最近一份日志到剪贴板并 toast 行数；无日志时提示先去他人主页点一次「···」。
- 构建修复（run #45 链接失败）：`DKInsMoreMenuProbe.h` 声明缺 `extern "C"` 包裹，.xm（C++）引用 `DKInsMoreMenuProbeScan/CopyLog` 时符号名与 .m 定义不匹配。已按项目其他头文件惯例补 `#ifdef __cplusplus extern "C"`；全仓核查同类跨 .m/.xm 声明，无其他同类问题。

## 0.7.7-ins6（2026-12-16）：修更多菜单按钮全失效 + 原生 sheet 叠出 + 样式照参考图收紧

- 用户实测 ins5：自绘菜单 9 项一个都不生效，原生底部 sheet 同时弹出叠在一起，卡太宽太高。根因：①覆盖层 tap 手势默认 cancelsTouchesInView=YES，子视图按钮触摸被取消（连复制抖音号都不生效）；②原生 sheet 从未隐藏；③转发只找 UIControl/手势祖先，原生四宫格/列表行多为 collection/table cell，选中走 delegate，转发落空。
- 修：遮罩手势只响应点在遮罩本身且 cancelsTouchesInView=NO，绝不取消按钮触摸；识别到原生 sheet 后立刻 hidden+alpha=0+禁用交互，只显示自绘菜单，关闭/点项后保持隐藏 dismiss 不留残影；呈现时捕获每项原生目标视图（cell/control/行祖先），点击按 UIControl sendActions → collection cell delegate didSelect → table cell delegate didSelect → tap 手势 target/action → touches 序列转发，兜底 dismiss 不抢已呈现新页。
- 加朋友隐私禁用态（原生灰字「由于对方的隐私设置，暂时无法添加」）自绘菜单同步置灰不可点；复制抖音号写剪贴板不变。
- 样式严格照用户参考图收紧：卡宽屏宽 55%、行高 44pt、圆角 20、图标 19pt、字号 16、贴右上角；举报红色其余白色。分页图标视觉盒 20.5→22pt，符号与截图一致（九宫格/时钟/购物袋/书签/双向箭头/播放框/爱心）。
- INS 主页关时零副作用不变。

## 0.7.7-ins5（2026-12-16）：美化作品栏分页图标

- 用户截图七栏（作品/日常/橱窗/收藏/推荐/音乐/喜欢）图标改 SF Symbols 统一线性描边：作品 `square.grid.3x3` 九宫格、日常 `clock`、橱窗 `bag`、收藏 `bookmark`、推荐 `repeat`、音乐 `play.square`（圆角框+播放三角）、喜欢 `heart`；私密/Reels/标记同步换 `lock`/`play.rectangle`/`person.crop.square`。统一归一化到 24×24 画布 20.5pt 视觉盒居中，线宽/圆角端点一致；选中 semibold 实色（袋/书签/心/锁用 fill 变体），未选中 regular 灰色，暗黑主页清晰。
- 分类映射补全：此前日常/推荐落九宫格、橱窗落标记图标，现按七栏功能一一对应；自己与他人主页都生效，单栏左靠齐/多栏等宽/点击区域不变。
- 符号缺失时回退手绘矢量路径（新增时钟/购物袋/双向箭头手绘，九宫格间距微调）；INS 主页关时图标完全原生，零副作用。

## 0.7.7-ins4（2026-12-16）：修更多菜单样式未生效

- 用户截图证实原生菜单是底部半屏 sheet（顶部昵称+抖音号复制、四宫格分享名片/发私信/举报/拉黑、列表行设置备注/不让她看/加朋友/关注），无单独复制抖音号行。识别到该 sheet 后覆盖自绘深色毛玻璃菜单（右上悬浮卡、截图 9 项顺序、左侧线性图标、举报红色），点击转发原生按钮 target/action，复制抖音号解析顶部标签文本写剪贴板；原生缺对应按钮的项不出现并在调试日志标明。

- ins3 只 hook DUXPopover 识别主页更多菜单，用户实测样式未生效。DYveil 证据：DUXPopover 在 DYveil 里只用于作品栏「最新/最热」排序小气泡，他人主页「···」菜单并非该类（抖音弹层另有 DUXContentSheet）。
- 改多入口扫描：UIViewController present、DUXContentSheet viewDidAppear/layout、DUXPopover 三路都扫菜单文字；识别放宽为截图 9 项命中 >=3 项（覆盖不让他看/不让她看等变体），不再要求举报/复制抖音号精确命中。
- 新增「更多菜单调试日志」开关（默认关）：开启后菜单呈现时 NSLog 打印根视图类名、命中数与全部标签文字，方便定位。
- INS 主页关时全部入口直接返回，零副作用不变。

## 0.7.7-ins3（2026-12-16，用户实测反馈四点）

- INS 主页自带暗黑：`DKInsPageInterfaceStyle` 在主页开启时恒返回深色，主页范围（头部/作品栏/列表/状态栏）强制深色配色，不再依赖「强制全局暗色」；双关走原判定零副作用。
- 他人主页只有一个「作品」栏时图标左靠齐（栏宽约 1/4 屏宽）；多栏仍等宽均分。
- 加好友按钮拆分开关：原开关改「隐藏自己主页右侧加好友按钮」，新增「隐藏他人主页右侧加好友按钮」（默认关/显示），互不影响。
- 主页右上角「更多」菜单按用户截图：他人主页内容与顺序固定 9 项（举报红/拉黑/不让她看/分享名片/发私信/设置备注/加朋友/关注/复制抖音号），毛玻璃圆角卡片 + 左侧线性图标；重排过滤原生菜单行、点击走原生，缺失项不虚构。自己主页原生项套同一样式。
- 作品栏图标换截图九宫格：作品/视频/合集/短剧统一 3×3 方形描边九宫格，自己与他人主页一致。

# CHANGES-dock.md — 二改版改动清单（弹性动画 + TikTok 图标）

## 0.7.7-ins2（2026-12-16）：只留 INS 主页，移除播放页 + 修启动黑屏

- 用户实测 ins1 进抖音黑屏卡死（INS 默认关）。根因嫌疑：① SystemThemeSync 的 isLightTheme hook 无条件劫持且 stub 语义错误（DKSystemInterfaceStyle(nil) 返回 Unspecified、DKAppearanceFollowsDouyin 恒 NO），抖音被恒判深色；② DKProfileSurfaceThemeActive 因 stub 恒真，暗色面机器在原生模式全开，UITableView/UICollectionView layoutSubviews hook 全局跑；③ DKAdjustPresentationAlphaForOwner stub 直接写 view.alpha，与 DYveil 的 owner 叠乘语义不符，可把宿主视图打到 0；④ 播放页 hook（Author setModel/willDisplay、TopBar、PlayerControls）INS 关闭时仍执行。
- 按用户决定只要主页：播放页 13 个实现文件整体墓碑化（VideoLayout/RightRail/AuthorHooks/AuthorView/PlayerControls/PlayerControlsView/LikeHooks/LikeAnimation/TopBar/MoreSheetView/CommentCaptionHeaderView/IconView/VariableBlurView），判定/刷新接口在 DKInstagramStyle.m 恒关空实现；设置注册与设置页只留主页相关 9 项。
- 门控：isLightTheme/UIWindow/主题通知全部加 DKInstagramStyleEnabled() 门；DKProfileSurfaceThemeActive 只认主页开关；UITableView/UICollectionView hook 原生模式直接 %orig 返回；stub 修正 DKSystemInterfaceStyle/DKPluginInterfaceStyle/DKAppearanceFollowsDouyin/DKNotifyPluginAppearanceDidChange 真实语义，DKAdjustPresentationAlphaForOwner 改空实现。
- 保留：ProfileHooks/ProfileViews + RuntimeBridge/NoteComposer/ContextSearchRouter/SystemThemeSync/Palette/FeedHorizontalWake + 设置。
- 同版追加「强制全局暗色」独立开关（默认关，与 INS 主页互相独立）：开启后全部 UIWindow overrideUserInterfaceStyle=Dark、isLightTheme 恒 NO、插件 trait 查询恒深色，切换即时生效；关闭恢复接管前原值。门控改为「INS 开启或强制暗色开启」，双关时全部入口走 %orig/直接返回零副作用。全局 trait/window 层实现，Lynx 页（商城/搜索）逐页适配待实测反馈。

## test2 提纯（2026-12-16）：合并 DYveil 2.6.8 的 Instagram 风格播放页 + 主页

- 来源 SOLHK/DYveil test 分支 2.6.8（commit 5f622d2，MIT 协议，与本项目同源）。
- 只取播放页（VideoLayout/RightRail/Author/PlayerControls/LikeAnimation/TopBar）+ 主页（ProfileHooks/ProfileViews）+ 共用地基（RuntimeBridge/IconView/Palette/VariableBlur/HDR/NoteComposer/MoreSheet/CommentCaption/ContextSearch/SystemThemeSync）。
- 砍掉 INS 底栏、首页信息流、消息页；对智能纯净/内容过滤/Dock 物理/刷新率/原画等模块的依赖改空实现 stub（DKInstagramPurifiedStubs.m）。
- DKKeys 并入 41 个 INS 开关；设置页新增「Instagram 风格」页；总开关默认「原生」（关闭），需手动切「Instagram风」启用。
- main 分支不动，本改动只在 test2 分支。

## v13 回滚（2026-12-12）：撤销 v13/v13.1/v13.2/v13.3，恢复到 v11 状态

- v13（侧边栏隐藏 + 消息时间标签 + 缓存管理）装上后抖音启动卡死（0x8BADF00D 启动看门狗，主线程在 dispatch_once 里等锁）；二分排查禁掉侧边栏 hook 的 v13.3 仍打不开，用户决定全部回滚。
- 本次回滚：删掉 v13 新增的 8 个文件（DKSideBarHide.xm、DKMessageTimeLabel.h/.xm、DKMessageTimeLayout.h、DKCacheCleaner.h/.m、DKCachePolicy.h、DKCacheSettings.xm），DKKeys.h、DouyinHeaders.h、DKTopBarSettings.xm、DKMessageCleanSettings.xm、DKSettingsLayout.m 恢复到 v11（commit a267eb94）的内容。
- v13/v13.1/v13.2/v13.3 的记录保留在下方，供查历史。

## v11.1（2026-12-11，回滚）：移除 v12/v12.1 一键清屏，恢复到 v11（上游 0.7.7 移植版）状态

- 用户反馈清屏效果不好用，决定回滚：删掉 v12 新增的 DKClearScreen.h/.xm，
  DKKeys.h、DKFeedMenuClean.xm、DKLongPressMenuSettings.xm 恢复到 v11（commit a705ca71）的内容，
  去掉 DKKeyFeedMenuClearScreen 开关、面板项追加逻辑、设置页「一键清屏」开关区。
- v12/v12.1 的记录保留在下方，供查历史。

## v12.1（2026-12-11，清屏补类 + 滚动补藏 + 调试日志）

- 修复 v12「一键清屏」效果差（用户真机截图，抖音 41.5.0，2026-12-11 22:26）：
  顶栏只变淡没藏掉、底部作者名/文案完全没动、底部进度条还在、收藏按钮残留，
  刷着刷着右侧收藏按钮、左侧名字/文案还会重新出现。
- 补类：DYYY 的 27 个类全量补回——v12 跳过的 17 个类在真机 41.5 上实际存在，
  之前按 DouyinHeaders.h（精选子集）跳过是误判；查找用 NSClassFromString，类不存在时自动跳过，补回零风险。
  另加 2 个有仓库内证据的类（不是猜的）：AWEFeedVideoButton（DouyinHeaders.h:17；
  DKInteractionAppearance.xm 证实右侧栏点赞/评论/收藏/分享按钮都是这个类，覆盖收藏按钮在其它容器里的情况）、
  AWEPlayInteractionUserProfileContainerView（DouyinHeaders.h:37；头像容器，覆盖左下角作者头像）。
  目标类名从 10 个增至 29 个。
- 滚动复现修法（选方案 2 定期复查，不选方案 1）：新视频的界面元素是异步建出来的，
  且 Feed 滑页时不一定重新触发 viewDidAppear，viewDidAppear + 0.5s 的一次性补藏盖不住晚到的视图。
  改为隐藏态下每 1.0s 复查一次（NSRunLoopCommonModes，滚动时也不停），只遍历当前播放页控制器的视图树
  （找不到时退回全窗口），恢复时停表；viewDidAppear 的一次性补藏保留。开关行为不变（点一次隐藏、再点一次恢复）。
- 调试：清屏执行那一刻用 NSLog（[DYKiller] 前缀，与仓库现有用法一致）输出一次 keyWindow 视图树的
  去重类名（带 * 的是本次已隐藏的类），补藏 tick 不输出；下次再有残留元素时按类名定位。
  查看：Mac 上接 Console.app 过滤 [DYKiller]，或用 idevicesyslog。
- 残留覆盖情况（逐项）：顶栏、进度条、作者名/文案——补回的 17 个类直接覆盖，应解决；
  收藏按钮——AWEFeedVideoButton 覆盖“它是右侧栏按钮类但不在右侧栈里”和“晚创建”两种情况，
  若仍出现说明它不是这个类，用调试日志定位；滚动复现——定期补藏覆盖晚到的视图（新元素最多闪现约 1 秒）。
- 只改 DKClearScreen.xm 与本文件；未改动弹性动画、TikTok 图标、清屏页逻辑、悬浮按钮；未 push、未触发构建。

## v12（2026-12-11，长按面板加「一键清屏」入口）

- 新功能：作品长按面板加一项「一键清屏」，点一下隐藏顶栏、右侧栏、文案等界面元素，只留视频画面；
  再长按进菜单点一次恢复。切视频后保持隐藏（新作品出现时补藏一次）。只做长按面板入口，不做悬浮按钮。
- 机制源自 huami1314/DYYY（MIT）的 DYYYFloatClearButton：遍历窗口按类名把界面视图透明度置 0，记入隐藏表，
  再点一次按记录的透明度恢复；只移植隐藏/恢复逻辑，不含 DYYY 的悬浮按钮。
  与抖音原生「清屏页」（DKPlaybackOverlay.xm）是两回事，未改动它。
- 新增文件：
  - `src/Features/LongPressMenu/DKClearScreen.h` / `.xm`：隐藏/恢复/补藏逻辑、面板项注入、切视频补藏钩子。
  - 开关 `DYKillerFeedMenuClearScreen`（`DKKeyFeedMenuClearScreen`，默认关，与媒体保存项一致）。
  - 面板项 actionType 7710：插件专用段 7701 起（7701–7705 媒体保存已用，7790 聊天贴纸保存已用）。
  - 图标 `ic_eyeslash_outlined_20`，文案「一键清屏」；点后先收起面板再执行隐藏（与 DKFeedRun 同一模式）。
- 改动文件：
  - `src/Shared/DKKeys.h`：加 `DKKeyFeedMenuClearScreen`。
  - `src/Features/LongPressMenu/DKFeedMenuClean.xm`：`setDataArray:` 的过滤逻辑不动，过滤后的结果里追加自定义项。
  - `src/Features/LongPressMenu/DKLongPressMenuSettings.xm`：作品长按菜单设置页顶部加「一键清屏」开关区。
- 目标抖音版本：本仓库适配 41.5.0（README），DYYY 的类名列表按 41.2.0 写。逐项核对头文件与全仓引用后，
  照搬 10 个有本地证据的类：AWEHPDiscoverFeedEntranceView、AWELeftSideBarEntranceView、DUXBadge、
  AWEBaseElementView、AWEElementStackView、AWEFeedTemplateAnchorView、AWEFeedAnchorContainerView、
  AWELandscapeFeedEntryView、AWENormalModeTabBar、AWEStoryProgressContainerView。
  跳过 17 个无本地证据的类（头文件无声明、全仓无引用）：AWEHPTopBarCTAContainer、
  AWEPlayInteractionDescriptionLabel、AWEUserNameLabel、ACCEditTagStickerView、AWESearchFeedTagView、
  AWEPlayInteractionSearchAnchorView、AFDRecommendToFriendTagView、AFDAIbumFolioView、DUXPopover、
  AWEMixVideoPanelMoreView、AWEHotSearchInnerBottomView、AWEHPSegmentControlScrollView、
  AWEVideoPlayDanmakuContainerView、AWEDanmakuContainerView、AWEStoryProgressSlideView、
  AWEDemaciaChapterProgressSlider、AWEPlayInteractionProgressContainerView。
  注意 DouyinHeaders.h 只是精选子集，「无本地证据」不等于「应用里一定不存在」。
- 自家视图排除：隐藏时跳过类名以 `DK` 开头的视图（玻璃底栏、悬浮按钮、倍速提示等）和 `AWELongPressPanel` 前缀的视图，
  一点清屏不会把自家 UI 藏掉；代价是玻璃底栏在清屏后仍可见。
- 已知限制（需真机验证）：本地无 Theos 工具链，未编译；41.5 上 AWEElementStackView / AWEBaseElementView
  是否已覆盖作者名与文案（旧版是独立的 AWEUserNameLabel / AWEPlayInteractionDescriptionLabel，已跳过），
  需真机看一次：若作者名/文案还露着，说明对应类名已改名，查到新类名后在 DKClearScreen.xm 里补一行即可
  （查找用 NSClassFromString，类不存在时自动跳过）。另：只 hook 了经典面板
  AWELongPressPanelTableViewController（与 DKFeedMenuClean 现有范围一致），若当前抖音走
  AWEModernLongPressPanelTableViewController 且它不是前者的子类，入口不会出现，需真机确认。
- 未改动：弹性动画、TikTok 图标、清屏页逻辑、control、Makefile、workflow；未 push、未触发构建。

## v11（2026-12-10，移植到上游 0.7.7）

- 上游 HierarchThurs/DYKiller 已更新到 0.7.7（tag DYKiller_0.7.7，提交 280e207，2026-12-10 发布）。
  0.7.6→0.7.7 共 41 个文件变更、9 个提交：播放页新增倍速持续生效/悬浮倍速按钮/自动连播与直播跳过、
  悬浮话题贴纸移除、设置页重构为可排序列表（渐变颜色改为内嵌可排序列表）、设置主题跟随与刷新机制完善；
  底栏仅 DKTabBarProbe.xm 一处调试输出改动，DKTabBarCollapse.xm 未动。
- 移植方式：三方合并（0.7.6 上游为基线 / v10 二改 / 0.7.7 上游）。二改触及 11 个文件，
  其中上游未改动的 9 个直接沿用 v10 版；双方都改的 2 个（DKSettingsLayout.m、DKKeys.h）
  用 git merge-file 合并，**无冲突**，逐项核对：上游 0.7.7 的改动全部保留（与 0.7.7 版 diff 仅差二改行），
  二改的合并收缩开关行与 TikTok 图标样式行/键均保留。
- 效果不变：上滑放大 1.12、松手恢复，下滑收缩 0.72，TikTok 图标，合并收缩默认开。
- 版本号跟随上游 control 0.7.7，包名不变；上游删除的
  src/Settings/DKSettingsGradientColorController.m 需同步从构建仓库删除（Makefile 用 find 收文件）。
- v10 源码备份：~/workspace/dykiller-dock-v10-backup-2026-12-10。

## v10（2026-12-09，移植到上游 0.7.6）

- 上游 HierarchThurs/DYKiller 已更新到 0.7.6（tag DYKiller_0.7.6，提交 806ce56）。
  0.7.4→0.7.6 共 68 个文件变更：评论区顶部标签/分页动态目录、聊天长按面板与表情面板液态玻璃、
  顶栏玻璃重构、头像外环开关、播放页目录框架等；底栏仅 DKTabBarCollapse.xm 一处修复
  （底栏隐藏时收缩圆键不再接收触摸）。
- 移植方式：三方合并（0.7.4 原版为基线 / v9 二改 / 0.7.6 上游）。二改触及 11 个文件，
  其中上游未改动的 8 个直接沿用 v9 版；双方都改的 3 个（DKTabBarCollapse.xm、
  DKSettingsLayout.m、DKKeys.h）用 git merge-file 合并，**无冲突**，上游新改动与二改
  （合并收缩开关、TikTok 图标样式行/键）均保留。
- 效果不变：上滑放大 1.12、松手恢复，下滑收缩 0.72，TikTok 图标，合并收缩默认开。
- 版本号跟随上游 control 0.7.6，包名不变；上游删除的
  src/Features/NoteDetail/DKNoteNativeTopBarGlass.xm 需同步从构建仓库删除（Makefile 用 find 收文件）。
- v9 源码备份：~/workspace/dykiller-dock-v9-backup-2026-12-09。
- v10 构建结果：run #11（48321390709，提交 e332e7d）Attempt #2 Success（2026-12-09 22:33 重跑，build 2m03s）；产物 DYKiller-0.7.6-11，sha256 02e5a8578ac18c8ac1917c161e5f1c6ac5a6b2f1443898bc6fb0c5ae3280881d，已解压到 ~/workspace/dykiller-build-10/，只交付 dylib（2026-12-10）。失败原因：#10 与 #11 首次尝试均因 GitHub 托管 macOS runner 未被接取而取消（Internal server error / capacity），非代码问题。

## v7（2026-12-01，用户提供 XHSBottomGlass 源码并指定其样式为目标：合并底栏样式 + 低栏收缩效果同时开启）

- **原项目实现要点（XHSBottomGlass，用户提供源码，逐行核对）**：
  合并样式 = 单个玻璃胶囊容纳全部按钮（发布键也在胶囊内），收缩时不换形态、图标保留（compact icon bar）；
  收缩变换 = 整体等比缩放 0.72，锚点底边中心（anchorPoint (0.5, 1.0)，frame 不变）；
  动画 = UIView 弹簧 0.28s、阻尼 0.86、BeginFromCurrentState；
  触发 = 按滚动 contentOffset 增量判定：向下滚过 8pt 收缩，合并样式下向上滚过 8pt 展开（拆分样式收缩则换成 238×38 小胶囊+红色圆键，与目标无关）。
- **移植到 DYKiller（在回滚后的 v2 代码上）**：
  - 新增开关 `DYKillerGlassTabBarMergedShrink`「合并收缩样式」，默认开（%ctor 播种），设置页在 液态玻璃 → 底栏。
  - 布局把收缩因子折进整组几何（胶囊+间隙+拍摄键等比缩、整组居中、底边不变），等效底边中心锚点；
    因子由 CADisplayLink 弹簧驱动（刚度 504、阻尼 38.6，按 XHS 的 0.28s/0.86 换算），布局逐帧读取。
  - 触发走原上下滑旁听手势：未开启动态收缩时，按位移增量累计（手指上滑累计 ≤ −8pt 收缩、反向 ≥ 8pt 展开），与 XHS 的增量判定一致。
  - 系统动态收缩接管或拆除底栏时因子复位；关闭本开关时布局恒按 1.0。
  - 与 DYKiller 的差异（如实记录）：拍摄键仍是胶囊右侧的独立圆键、随整组一起缩放，未做成 XHS 那样物理并入胶囊内部；v2 的松手果冻回弹保留。
- v7 构建结果：run #7（46568256052，提交 13f945e）Success，总耗时 2m7s；产物 DYKiller-0.7.4-7，sha256 03743d71078cb853e35d339ce7b0b20554ce7084511362fcff47ca9be9df952e，已解压到 ~/workspace/dykiller-build-7/，按用户要求只交付 dylib（2026-12-01）。

## v8（2026-12-01，用户反馈：下滑停止后就应该恢复原样的）

- 恢复时机改动：合并收缩不再等反向滑动展开——手势结束（下滑停止）即调用恢复，弹簧回 1.0；反向滑动展开保留。
  这是对 XHS 原行为的偏离（原项目收缩后保持、靠上滑展开），按用户要求执行。
- 合并收缩开启时不再叠加 v2 的松手果冻回弹（两者同时写宿主 transform 会打架，恢复弹簧本身即弹性 settle）。
- v8 构建结果：run #8（46569512187，提交 5bdcd37）Success，总耗时 2m8s；产物 DYKiller-0.7.4-8，sha256 0b90be1404c6110f3bff3d921b4975af492847a22014d7fc4d9aa4c0ea2cde08，已解压到 ~/workspace/dykiller-build-8/，按用户要求只交付 dylib（2026-12-01）。

## v9（2026-12-01，用户反馈：只有往下滑有效果，往上滑没效果）

- 原因：v8 里上滑（回看方向）只有「展开」一件事，底栏在展开态时上滑自然看不出变化；
  而用户要的是其 02:53 描述的效果——往上滑时先有一个「扩大」再缩放回正常。
- 改动：上滑增量过 8pt 改为触发放大（因子目标 1.12，同一弹簧驱动），手势结束统一收回 1.0。
  下滑收缩 0.72、停手恢复不变。放大倍率 1.12 为暂定值（整组居中，短暂轻微溢边），可按手感再调。

## v2 修复（2026-12-01，用户真机录屏反馈：上下滑动没有弹性回弹）

- **问题定位**：v1 的弹性只挂在「切 tab 的选中脉冲」和「收缩/展开的拍摄键」上；
  上下刷视频翻页这条路径**没有任何回弹触发点**——旁听上下滑的手势识别器原版只在
  动态收缩开启时才挂载，且只调用收缩/展开。用户录屏里胶囊只是随翻页淡入淡出，无形变。
- **修复**：
  - 手势旁听改常驻挂载（`DKGlassUpdate` 不再以 `gBarHost` 为条件调用 `DKTabBarCollapseAttach`）。
  - `DKTabBarCollapse.xm` 的 pan 处理：收缩/展开判定只在动态收缩开启时执行（未开启时不再
    误置 `_fired`）；未开启时，竖向滑动松手（位移+速度折算 ≥28pt）调用新增的
    `DKGlassTabBarPlayScrollBounce()`。
  - `DKGlassTabBarPlayScrollBounce()`（DKGlassTabBar.xm）：宿主先横向拉伸 ×1.07、纵向压扁
    ×0.89，再以 0.65s / 阻尼 0.42 的弹簧弹回当前缩放（过冲 = 果冻感）；拍摄圆键同步从
    ×0.88 弹回。收缩态不触发；0.35s 内重复触发只认第一次。与选中脉冲同机制，不动布局几何。
  - 新增常量：`kDKElasticScrollStretchX / SquashY / Duration / Damping / Velocity`
    （DKGlassTabBar.xm 弹性参数区）。
- **与动态收缩的关系**：开着动态收缩时上滑仍是收缩成圆键（原设计），不叠加果冻回弹；
  果冻回弹对应的是原帖演示里未开收缩、刷视频时胶囊的动态表现。

基于 DYKiller 0.7.4 公开源码。范围只有两样，对应原帖「新增底部 Dock 栏交互动画，丰富液态玻璃的
动态表现」+ 一套 TikTok 风格图标：

1. **弹性交互动画**：在原版自有动画路径上加弹簧时序与附加形变（选中切换的宿主缩放脉冲、
   拍摄圆键随收缩/展开的缩放弹性），参数集中成常量待真机调。
2. **TikTok 图标样式**：设置里可选原版 / TikTok 风格，自绘出图切换。

未改 control 的包名与版本号，未加新依赖，未 git init。

> 纠偏记录：本项目曾有一版「Dock 模式」几何改动（宽度封顶留边距、底部抬高 8pt、platter
> 圆角钉 capsule、Dock 开关与偏好键）。用户指出原版已是悬浮玻璃胶囊、几何不是二改内容，
> 该版改动已**全部撤销**：`DKKeyGlassTabBarDockMode` 键、守卫表条目、「Dock 模式」设置行与
> 联动登记、DKGlassTabBar.xm 内的 Dock 常量 / `DKGlassDockEnabled` / `gDockCompressed` /
> landBottom / 圆角钉 / 几何状态 Dock 标记均已删除，DKGlassTabBar.xm 除下述动画改动与 items
> 签名的 icon 段外与原版 0.7.4 逻辑等价。

## 弹性动画（src/Features/TabBar/DKGlassTabBar.xm）

先摸清的原版动画路径（决定了能改什么）：

| 路径 | 谁在驱动 | 本版处理 |
|---|---|---|
| 收缩/展开的胶囊↔圆键形变 | UIKit 私有：`UITabBarController.tabBarMinimizeBehavior` + visual provider 的 `setMinimized:`，DKTabBarCollapse.xm 只拦截 platter 的 bounds/center/frame 改写形变终点 | **曲线受限，不硬改**（见下「受限路径」）；只在自有视图（拍摄圆键）上叠加弹性 |
| 选中项的玻璃透镜移动 | UITabBar 内部（iOS 26 液态玻璃选区动画） | **曲线受限**；改为在选中变化时给宿主叠加一次自有弹簧缩放脉冲 |
| 拍摄圆键随收缩/展开淡入淡出 | 自有代码 `DKGlassAnimatePlusKey`（原版已是弹簧，只是参数硬编码 0.4 / 0.86） | 参数常量化 + 加缩放弹性 |
| 底栏出现/隐藏 | 玻璃栏是抖音底栏的子视图，显隐/透明度靠层级继承跟随，无自有动画路径 | **无路径可加**，不动 |

具体改动：

- **弹簧参数常量**（文件顶部，第 60–69 行，真机调参只改这一组）：
  - 选中脉冲：`kDKElasticSelectionDip = 0.94`、`kDKElasticSelectionDuration = 0.55`、
    `kDKElasticSelectionDamping = 0.55`、`kDKElasticSelectionVelocity = 0.0`
  - 拍摄圆键：`kDKElasticPlusDuration = 0.45`、`kDKElasticPlusDamping = 0.72`、
    `kDKElasticPlusVelocity = 0.0`、`kDKElasticPlusMinScale = 0.5`
- **选中切换脉冲**：`DKGlassSyncItems` 新增镜像选中下标跟踪（`gLastMirroredSelected`，
  首次同步不算切换；收缩态不触发），变化时置 `gPendingSelectionPulse`；`DKGlassUpdate`
  在本轮布局全部落定后调用新增的 `DKGlassPlaySelectionPulse()`——宿主 transform 先压到
  当前缩放 × 0.94，再用 `animateWithDuration:usingSpringWithDamping:0.55` 弹簧回弹。
  宿主 transform 的 model 值由 `DKGlassLayoutGlass` 逐帧维护（capsuleScale），动画块写入的
  正是同一终值，布局比较相等不会打断 presentation 层回弹。`DKGlassTeardown` 复位两个新状态。
- **拍摄圆键弹性**：`DKGlassAnimatePlusKey` 改用上面的常量（时长 0.4→0.45、阻尼 0.86→0.72），
  动画块除 alpha 外同时写 transform：收缩时缩到 0.5 倍，展开时回弹到 identity。圆键 transform
  无其他写入方，不与布局冲突；触发点不变（`DKGlassTabBarSetCollapsed` 与
  `DKGlassTabBarPlatterDidShow`，即手动收缩与点圆键系统展开两条路都覆盖）。
- 红线：只改时序/曲线/附加形变，不动任何布局几何与状态机；动态收缩关闭时圆键动画不触发
  （原版触发条件未变），选中脉冲不依赖任何新开关、幅度只有 6%，属附加表现层。

### 受限路径（如实记录，未硬 hack）

1. **收缩/展开形变曲线**：形变由 UIKit 私有 visual provider 内部的动画器执行，公开面只有
   `setMinimized:` 布尔入口与 platter 几何拦截点，没有时序曲线接口。要改曲线只能 swizzle
   私有动画器内部方法，系统改名/改实现即崩，故不做；弹性只叠加在自有圆键上，胶囊本体的
   收缩手感仍是系统原曲线。
2. **选中透镜动画曲线**：同理是 UITabBar 内部动画，无公开接口；本版以宿主缩放脉冲叠加
   弹性观感，不触碰透镜本身。
3. **底栏出现/隐藏**：玻璃栏显隐靠继承抖音底栏（挂载设计如此），代码里没有可插入的
   自有显隐动画点；若要做出入场弹性需另建挂载层，超出「只改时序」的范围，未做。

## 新增偏好键（src/Shared/DKKeys.h）

| 键名常量 | NSUserDefaults 键 | 类型 / 取值 | 默认 |
|---|---|---|---|
| `DKKeyTabBarIconStyle`（第 100 行） | `DYKillerTabBarIconStyle` | 整数单选：0 原版 / 1 TikTok 风格 | 0（原版） |

- 不进玻璃守卫表：自绘图标在原生底栏（单图标 / 图标+文字样式）同样出图，与 `DKKeyTabBarStyle`
  同口径，不依赖 iOS 26。经 `DKMakeChoice` 工厂声明落盘值，自动进备份。

## 设置页（src/Settings/DKSettingsLayout.m）

- 「液态玻璃 (iOS26+)」页 →「底栏」分区，在「悬浮玻璃底栏」行之后新增一行：
  `DKKeyTabBarIconStyle`（图标 `ic_star_outlined_20`，取代码库内已在用的图标名）。无前置依赖，不登记联动。

## 图标改动明细

### src/Features/TabBar/DKTabBarIcons.h / .m（出图切换）
- 新增枚举 `DKTabBarIconStyle`（Original=0 / TikTok=1）与 `DKTabBarCurrentIconStyle()`（读 `DKKeyTabBarIconStyle`，越界按原版）。
- `DKTabBarIconTemplate`：缓存键加入样式（`tab|<tabID>|<selected>|<style>`，切换不用清缓存）；TikTok 时改调 `DKTabBarDrawTikTokGlyph`，否则走原 `DKTabBarDrawGlyph`。玻璃底栏与原生底栏共用此入口，两处同时生效。

### src/Features/TabBar/DKTabBarIconDraw.h / .m（TikTok 画法）
- 新增 `DKTabBarDrawTikTokGlyph()`：同一 24×24 网格、线宽 1.6（`kDKTikTokLineWidth`，第 331 行），复用既有 `DKBeginGlyph` / `DKDrawPath` / `DKDrawCircle` 与 Clear 挖空原语。图形全部代码矢量手写，未取任何应用素材。
- 按用户提供的目标二改版实机截图（底栏近景）对齐细节：
  - 首页：未选中为屋顶+屋身+门洞描边；选中为实心房子剪影，门洞是底部中央一条窄竖槽（宽 1.9、圆顶，填充后挖出），与截图一致。
  - 朋友：双人描边——前人（左、大）头圆+肩弧，后人（右上、小）头圆+肩弧；选中为同色实心。
  - 消息：圆角气泡 + 左下小尾巴，气泡内一条居中偏左短横线（截图样式）；选中为实心气泡、横线挖出。无圆点（区别于原版三圆点）。
  - 我：单人轮廓——头圆 + 肩弧；选中为实心。
  - 商城：TikTok 无此 tab，按同风格补简洁购物袋描边，保证自绘覆盖不缺项。
- 截图中胶囊内无加号键：与原版结构一致（拍摄键本就在胶囊外、是独立圆键），未作改动。
- 截图右侧圆盘是头像照片：按用户补充说明**不做**头像渲染（用户默认隐藏头像），圆盘保持原版的拍摄圆键。

### src/Features/TabBar/DKGlassTabBar.xm（图标联动部分）
- `DKGlassSyncItems`：items 签名加入图标样式（`style%ld|icon%ld|`），换图标样式即重建 items 重新出图；图标样式为默认 0 时签名恒定、行为与原版一致（签名是运行时内部串，不落盘）。

### src/Features/TabBar/DKTabBarAppearanceSettings.xm
- 注册「图标样式」单选（原版 / TikTok 风格），`DKSettingsOnChange` → `DKTabBarAppearanceRefresh()`（与「底栏样式」同路径，即时刷新两种底栏）。

### src/Features/TabBar/DKTabBarAppearance.xm
- 探针状态 `DKTabBarAppearanceStatus` 追加一行「图标样式 = 原版 / TikTok 风格」，仅诊断输出。

## 可调常量一览

| 常量 | 值 | 位置 | 作用 |
|---|---|---|---|
| `kDKElasticSelectionDip` | 0.94 | DKGlassTabBar.xm 第 61 行 | 选中脉冲先压到的比例（相对当前缩放） |
| `kDKElasticSelectionDuration` | 0.55 s | DKGlassTabBar.xm 第 62 行 | 选中脉冲弹簧时长 |
| `kDKElasticSelectionDamping` | 0.55 | DKGlassTabBar.xm 第 63 行 | 选中脉冲阻尼，越小过冲越明显 |
| `kDKElasticSelectionVelocity` | 0.0 | DKGlassTabBar.xm 第 64 行 | 选中脉冲初速 |
| `kDKElasticPlusDuration` | 0.45 s | DKGlassTabBar.xm 第 66 行 | 拍摄圆键弹簧时长 |
| `kDKElasticPlusDamping` | 0.72 | DKGlassTabBar.xm 第 67 行 | 拍摄圆键阻尼 |
| `kDKElasticPlusVelocity` | 0.0 | DKGlassTabBar.xm 第 68 行 | 拍摄圆键初速 |
| `kDKElasticPlusMinScale` | 0.5 | DKGlassTabBar.xm 第 69 行 | 圆键收缩时的最小缩放 |
| `kDKTikTokLineWidth` | 1.6 | DKTabBarIconDraw.m 第 331 行 | TikTok 字形线宽（24 网格单位） |

## 红线自查

- 图标样式 = 原版时：出图走原 `DKTabBarDrawGlyph`、原缓存内容（键格式变化只影响缓存命名，不影响图）；签名串多了恒定的 `icon0|` 段，不改变重建判定结果。
- 动画改动不触碰任何布局几何、测量与状态机判定；新增的只有 transform/alpha 的动画写入（宿主 transform 仅在选中变化那一轮、且在布局落定后写）。
- 未触碰底栏以外的功能；未改 control、Makefile；未引入新依赖（只用文件内已出现过的 UIKit / objc runtime API）。

## 没把握、需要真机验证的点

1. **编译未经验证**：本地无 Theos 工具链。已做的静态复查：逐文件通读改动区、括号配平、Dock 残留全仓 grep 为零、TikTok 字形用与仓库相同的算法栅格化出图与截图逐个对照过。首次 CI 编译仍可能暴露个别语法/类型问题。
2. **选中脉冲手感**：压 6% + 阻尼 0.55 的过冲幅度是否「明显但不过头」，只能真机看；太肉就调小 Dip（0.97）或调大 Damping（0.7），太弹反之。参数都在 DKGlassTabBar.xm 第 61–64 行。
3. **脉冲与系统透镜动画叠加**：切换 tab 时系统透镜正在移动，宿主同时整体缩放，两者叠加是否违和（透镜相对位移被缩放放大/缩小 6%）需真机确认；若冲突明显，备选是把脉冲改到拍摄圆键或只在非透镜路径触发。
4. **脉冲触发时机**：经 `DKGlassScheduleMirror` 异步补读路径置位的脉冲要等下一轮 `DKGlassUpdate` 才播放，可能晚一帧；快速连续切 tab 时 `BeginFromCurrentState` 会接续当前 presentation 值，是否出现叠加抖动需真机连点验证。
5. **圆键缩放与系统形变的同步感**：圆键弹簧（0.45 s）与系统形变时长不一定一致，可能先弹完或后弹完；且展开走 `PlatterDidShow` 时机（胶囊一显示即触发），与形变开始的先后需真机对齐，必要时给展开加少量 delay（改 `DKGlassAnimatePlusKey` 调用处或常量化一个延迟）。
6. **TikTok 字形像不像**：已按截图栅格化自检（实心房子+窄门槽、双人、带短横线气泡、单人），但最终大小只有 24–26pt，真机上短横线、门槽这类细部是否糊掉，需实机看；糊了就加大 `kDKTikTokLineWidth` 或加宽槽/线。
7. **图标样式的作用范围**：与原版一致——「底栏样式 = 默认」时玻璃底栏显示文字标题图、不显示自绘图标，此时切 TikTok 只有收缩圆键图标变化；要看到四个图标需把「底栏样式」设为单图标或图标+文字（设置说明里已写明）。

## 回滚（2026-12-01）

应用户要求，代码整体回滚到 v2（文件内容与提交 83faa39 一致），撤销 v3–v5 的跟手弹性收缩与翻页放大改动。v3–v5 的改动记录保留在 Git 历史中，需要时可再取回。
- 回滚构建结果：run #6（46560036721，提交 bfdea32）Success，总耗时 2m0s；产物 DYKiller-0.7.4-6，sha256 d92eee88503dcdd91a3e568c3a6d654b458b5d273b469b4c8d77d93f4f16d187，已解压到 ~/workspace/dykiller-build-6/，按用户要求只交付 dylib（2026-12-01）。
- v9 构建结果：run #9（46570341343，提交 22e92b7）Success，总耗时 1m56s；产物 DYKiller-0.7.4-9，sha256 037cf4a206ca724106e6d4a9ada423245f000824ee9d2b76480ac93a121061ad，已解压到 ~/workspace/dykiller-build-9/，按用户要求只交付 dylib（2026-12-01）。
