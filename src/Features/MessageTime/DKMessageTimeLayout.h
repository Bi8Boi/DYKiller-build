// 参考 DY778 DY778MessageLayout.h（MIT）移植，逻辑保持一致。
#ifndef DKMT_MESSAGE_LAYOUT_H
#define DKMT_MESSAGE_LAYOUT_H
#include <math.h>
#include <stddef.h>

typedef struct { double x, y, width, height; } DKMTLayoutRect;
typedef enum { DKMTLayoutRight, DKMTLayoutAbove, DKMTLayoutBelow, DKMTLayoutLeft } DKMTLayoutPosition;
typedef struct { double width, height; int visible; DKMTLayoutPosition position; } DKMTLayoutItem;
typedef struct { DKMTLayoutRect time, recall; int timeVisible, recallVisible; DKMTLayoutPosition timePosition, recallPosition; } DKMTMessageLayoutResult;
static inline double DKMTLayoutMax(double a, double b) { return a > b ? a : b; }
static inline double DKMTLayoutMin(double a, double b) { return a < b ? a : b; }
static inline int DKMTLayoutIntersects(DKMTLayoutRect a, DKMTLayoutRect b) {
    return a.width > 0 && a.height > 0 && b.width > 0 && b.height > 0 &&
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;
}
static inline int DKMTLayoutFits(DKMTLayoutRect r, DKMTLayoutRect bounds, const DKMTLayoutRect *obstacles, size_t count) {
    if (!isfinite(r.x + r.y + r.width + r.height + bounds.x + bounds.y + bounds.width + bounds.height) || bounds.width <= 0 || bounds.height <= 0 || r.width <= 0 || r.height <= 0 ||
        r.x < bounds.x + 4 || r.y < bounds.y + 2 ||
        r.x + r.width > bounds.x + bounds.width - 4 || r.y + r.height > bounds.y + bounds.height - 2) return 0;
    for (size_t i = 0; i < count; i++) if (DKMTLayoutIntersects(r, obstacles[i])) return 0;
    return 1;
}
static inline DKMTLayoutRect DKMTLayoutCandidate(DKMTLayoutRect bubble, double width, double height, DKMTLayoutPosition position, int outgoing) {
    const double gap = 5;
    DKMTLayoutRect r = {bubble.x, bubble.y, width, height};
    if (position == DKMTLayoutRight) { r.x = bubble.x + bubble.width + gap; r.y = bubble.y + (bubble.height - height) / 2; }
    else { r.x = outgoing ? bubble.x + bubble.width - width : bubble.x; r.y = position == DKMTLayoutAbove ? bubble.y - height - 3 : bubble.y + bubble.height + 3; }
    return r;
}
static inline int DKMTLayoutRightColumn(DKMTLayoutRect bounds, DKMTLayoutRect candidate,
    const DKMTLayoutRect *obstacles, size_t count, DKMTLayoutRect *result) {
    double minY = bounds.y + 2, maxY = bounds.y + bounds.height - candidate.height - 2;
    if (maxY < minY) return 0;
    candidate.y = DKMTLayoutMax(minY, DKMTLayoutMin(maxY, candidate.y));
    if (DKMTLayoutFits(candidate, bounds, obstacles, count)) { *result = candidate; return 1; }
    double nearest = INFINITY;
    // 整列绕开已有 label 移动；其 x 永不越过气泡。
    for (size_t i = 0; i < count; i++) {
        if (candidate.x >= obstacles[i].x + obstacles[i].width || candidate.x + candidate.width <= obstacles[i].x) continue;
        double edges[2] = {obstacles[i].y - candidate.height - 2, obstacles[i].y + obstacles[i].height + 2};
        for (size_t edge = 0; edge < 2; edge++) {
            DKMTLayoutRect shifted = candidate; shifted.y = edges[edge];
            double distance = fabs(shifted.y - candidate.y);
            if (distance < nearest && DKMTLayoutFits(shifted, bounds, obstacles, count)) { *result = shifted; nearest = distance; }
        }
    }
    return isfinite(nearest);
}
static inline int DKMTLayoutRightPlace(DKMTLayoutRect bounds, DKMTLayoutRect candidate,
    const DKMTLayoutRect *obstacles, size_t count, DKMTLayoutRect *result) {
    if (DKMTLayoutRightColumn(bounds, candidate, obstacles, count, result)) return 1;
    // 最近的一列可能已被另一插件占用。让我们的两个 label 保持
    // 在一起，并在其右侧尝试一小组有限的列。
    double columns[8]; size_t columnsCount = 0;
    for (size_t i = 0; i < count; i++) {
        double x = obstacles[i].x + obstacles[i].width + 3;
        if (!isfinite(x) || x <= candidate.x || x + candidate.width > bounds.x + bounds.width - 4) continue;
        size_t position = 0;
        while (position < columnsCount && columns[position] < x) position++;
        if (position < columnsCount && columns[position] == x) continue;
        if (position >= 8) continue;
        if (columnsCount < 8) columnsCount++;
        for (size_t j = columnsCount - 1; j > position; j--) columns[j] = columns[j - 1];
        columns[position] = x;
    }
    for (size_t i = 0; i < columnsCount; i++) {
        DKMTLayoutRect shifted = candidate; shifted.x = columns[i];
        if (DKMTLayoutRightColumn(bounds, shifted, obstacles, count, result)) return 1;
    }
    return 0;
}
static inline DKMTLayoutRect DKMTMirrorColumn(DKMTLayoutRect r, DKMTLayoutRect bounds) {
    r.x=bounds.x+bounds.width-(r.x-bounds.x)-r.width; return r;
}
static inline int DKMTLayoutLeftPlace(DKMTLayoutRect bounds, DKMTLayoutRect bubble, DKMTLayoutItem item,
    const DKMTLayoutRect *obstacles, size_t count, DKMTLayoutRect *result) {
    DKMTLayoutRect mirrored[132], placed;
    if (count>132 || (count && !obstacles)) return 0;
    for (size_t i=0;i<count;i++) mirrored[i]=DKMTMirrorColumn(obstacles[i],bounds);
    DKMTLayoutRect r=DKMTLayoutCandidate(DKMTMirrorColumn(bubble,bounds),item.width,item.height,DKMTLayoutRight,0);
    if (!DKMTLayoutRightPlace(bounds,r,mirrored,count,&placed)) return 0;
    *result=DKMTMirrorColumn(placed,bounds); return 1;
}
static inline int DKMTLayoutPlace(DKMTLayoutRect bounds, DKMTLayoutRect bubble, DKMTLayoutItem item, int outgoing,
    const DKMTLayoutRect *obstacles, size_t count, DKMTLayoutRect *result, DKMTLayoutPosition *resolved) {
    if (!isfinite(item.width + item.height) || item.width <= 0 || item.height <= 0) return 0;
    if (item.position==DKMTLayoutLeft && DKMTLayoutLeftPlace(bounds,bubble,item,obstacles,count,result)) { *resolved=DKMTLayoutLeft; return 1; }
    DKMTLayoutPosition order[3] = {DKMTLayoutRight, DKMTLayoutBelow, DKMTLayoutAbove};
    if (item.position == DKMTLayoutBelow || item.position == DKMTLayoutAbove) order[0] = item.position;
    if (item.position == DKMTLayoutBelow) { order[1] = DKMTLayoutRight; order[2] = DKMTLayoutAbove; }
    if (item.position == DKMTLayoutAbove) { order[1] = DKMTLayoutBelow; order[2] = DKMTLayoutRight; }
    for (size_t p = 0; p < 3; p++) {
        DKMTLayoutRect r = DKMTLayoutCandidate(bubble, item.width, item.height, order[p], outgoing);
        if (order[p] == DKMTLayoutRight) {
            if (DKMTLayoutRightPlace(bounds, r, obstacles, count, result)) { *resolved = DKMTLayoutRight; return 1; }
            continue;
        }
        if (DKMTLayoutFits(r, bounds, obstacles, count)) { *result = r; *resolved = order[p]; return 1; }
    }
    return 0;
}
static inline DKMTMessageLayoutResult DKMTComputeMessageLayout(DKMTLayoutRect bounds, DKMTLayoutRect bubble,
    DKMTLayoutItem time, DKMTLayoutItem recall, int outgoing, const DKMTLayoutRect *obstacles, size_t count) {
    DKMTMessageLayoutResult result = {0};
    if (count > 128 || (count && !obstacles) || bubble.width <= 0 || bubble.height <= 0 || !isfinite(bubble.x + bubble.y + bubble.width + bubble.height)) return result;
    DKMTLayoutRect occupied[131];
    size_t used = 0;
    for (size_t i = 0; i < count; i++) occupied[used++] = obstacles[i];
    occupied[used++] = bubble;
    if (time.visible && recall.visible && time.position == recall.position) {
        DKMTLayoutItem group = {DKMTLayoutMax(time.width, recall.width), time.height + recall.height + 2, 1, time.position};
        DKMTLayoutRect placed;
        DKMTLayoutPosition position;
        if (DKMTLayoutPlace(bounds, bubble, group, outgoing, occupied, used, &placed, &position)) {
            result.time = (DKMTLayoutRect){placed.x, placed.y, time.width, time.height};
            result.recall = (DKMTLayoutRect){placed.x, placed.y + time.height + 2, recall.width, recall.height};
            result.timeVisible = result.recallVisible = 1;
            result.timePosition = result.recallPosition = position;
        }
        // 绝不把共享列拆成互不相关的单个 label。
        return result;
    }
    if (time.visible) {
        result.timeVisible = DKMTLayoutPlace(bounds, bubble, time, outgoing, occupied, used, &result.time, &result.timePosition);
        if (result.timeVisible) occupied[used++] = result.time;
    }
    if (recall.visible) result.recallVisible = DKMTLayoutPlace(bounds, bubble, recall, outgoing, occupied, used, &result.recall, &result.recallPosition);
    return result;
}
// 兜底：把状态放进消息的绘制区域内，绝不放到行外。
static inline DKMTLayoutRect DKMTStatusFallbackRect(DKMTLayoutRect bounds, DKMTLayoutRect bubble, double width, double height) {
    DKMTLayoutRect empty = {0};
    if (!isfinite(bounds.x + bounds.y + bounds.width + bounds.height + bubble.x + bubble.y + bubble.width + width + height) || bounds.width < 24 || bounds.height < 16 || width <= 0 || height <= 0) return empty;
    width = DKMTLayoutMin(width, bounds.width - 8); height = DKMTLayoutMin(height, bounds.height - 4);
    return (DKMTLayoutRect){DKMTLayoutMax(bounds.x + 4, DKMTLayoutMin(bubble.x + bubble.width - width, bounds.x + bounds.width - width - 4)),
        DKMTLayoutMax(bounds.y + 2, DKMTLayoutMin(bubble.y + 2, bounds.y + bounds.height - height - 2)), width, height};
}
// 三个各自配置的装饰项；状态标记优先于时间标签。
typedef struct { DKMTLayoutRect frames[3]; int visible[3]; DKMTLayoutPosition positions[3]; int statusFallback; } DKMTDecorationLayoutResult;
static inline DKMTDecorationLayoutResult DKMTPlaceDecorations(DKMTLayoutRect bounds, DKMTLayoutRect bubble,
    const DKMTLayoutItem items[3], int outgoing, const DKMTLayoutRect *obstacles, size_t count) {
    DKMTDecorationLayoutResult result = {0};
    if (count > 128 || (count && !obstacles) || !isfinite(bubble.x + bubble.y + bubble.width + bubble.height) || bubble.width <= 0 || bubble.height <= 0) return result;
    DKMTLayoutRect occupied[132]; size_t used = 0;
    for (size_t i = 0; i < count; i++) occupied[used++] = obstacles[i];
    occupied[used++] = bubble;
    int processed[3] = {0}, order[3] = {1, 2, 0};
    for (int priority = 0; priority < 3; priority++) {
        int first = order[priority]; if (processed[first] || !items[first].visible) continue;
        DKMTLayoutItem group = {0, 0, 1, items[first].position}; int members[3], total = 0;
        for (int i = 0; i < 3; i++) if (!processed[i] && items[i].visible && items[i].position == group.position) {
            processed[i] = 1; members[total++] = i;
            group.width = DKMTLayoutMax(group.width, items[i].width); group.height += items[i].height + (total > 1 ? 2 : 0);
        }
        DKMTLayoutRect frame; DKMTLayoutPosition position;
        if (!DKMTLayoutPlace(bounds, bubble, group, outgoing, occupied, used, &frame, &position)) continue;
        double y = frame.y;
        for (int n = 0; n < total; n++) {
            int i = members[n]; result.frames[i] = (DKMTLayoutRect){frame.x, y, items[i].width, items[i].height};
            result.visible[i] = 1; result.positions[i] = position; y += items[i].height + 2;
        }
        occupied[used++] = frame;
    }
    return result;
}
static inline DKMTDecorationLayoutResult DKMTComputeDecorationLayout(DKMTLayoutRect bounds, DKMTLayoutRect bubble,
    DKMTLayoutItem time, DKMTLayoutItem recall, DKMTLayoutItem edit, int outgoing, const DKMTLayoutRect *obstacles, size_t count) {
    DKMTLayoutItem items[3] = {time, recall, edit};
    DKMTDecorationLayoutResult result = {0};
    if (count > 128 || (count && !obstacles)) return result;
    result = DKMTPlaceDecorations(bounds, bubble, items, outgoing, obstacles, count);
    if ((recall.visible && !result.visible[1]) || (edit.visible && !result.visible[2])) {
        items[0].visible = 0;
        result = DKMTPlaceDecorations(bounds, bubble, items, outgoing, obstacles, count);
    }
    if ((recall.visible && !result.visible[1]) || (edit.visible && !result.visible[2])) {
        // 空间耗尽时，仍让两个安全标记在短行内可读。
        int both = recall.visible && edit.visible;
        int horizontal = both && recall.height + edit.height + 2 > bounds.height - 4;
        double width = both ? (horizontal ? recall.width + edit.width + 4 : DKMTLayoutMax(recall.width, edit.width)) : (recall.visible ? recall.width : edit.width);
        double height = both ? (horizontal ? DKMTLayoutMax(recall.height, edit.height) : recall.height + edit.height + 2) : (recall.visible ? recall.height : edit.height);
        DKMTLayoutRect frame = DKMTStatusFallbackRect(bounds, bubble, width, height);
        result.visible[0] = result.visible[1] = result.visible[2] = 0;
        result.statusFallback = 1;
        if (frame.width <= 0 || frame.height <= 0) return result;
        if (!both) { int i = recall.visible ? 1 : 2; result.frames[i] = frame; result.visible[i] = 1; }
        else if (horizontal) {
            double firstWidth = DKMTLayoutMin(recall.width, (frame.width - 4) * .5);
            result.frames[1] = (DKMTLayoutRect){frame.x, frame.y, firstWidth, frame.height};
            result.frames[2] = (DKMTLayoutRect){frame.x + firstWidth + 4, frame.y, frame.width - firstWidth - 4, frame.height};
            result.visible[1] = result.visible[2] = 1;
        } else {
            result.frames[1] = (DKMTLayoutRect){frame.x, frame.y, frame.width, recall.height};
            result.frames[2] = (DKMTLayoutRect){frame.x, frame.y + recall.height + 2, frame.width, edit.height};
            result.visible[1] = result.visible[2] = 1;
        }
    }
    return result;
}

static inline DKMTDecorationLayoutResult DKMTChatLayout(DKMTLayoutRect bounds, DKMTLayoutRect bubble,
    DKMTLayoutRect primary, DKMTLayoutItem time, DKMTLayoutItem recall, DKMTLayoutItem edit,
    int outgoing, const DKMTLayoutRect *obstacles, size_t count) {
    DKMTLayoutPosition side=outgoing ? DKMTLayoutLeft : DKMTLayoutRight;
    if (outgoing && time.position==DKMTLayoutRight) time.position=DKMTLayoutLeft;
    int sameAnchor=bubble.x==primary.x && bubble.y==primary.y && bubble.width==primary.width && bubble.height==primary.height;
    DKMTLayoutItem hidden={0};
    DKMTDecorationLayoutResult r=DKMTComputeDecorationLayout(bounds,bubble,sameAnchor ? time : hidden,recall,edit,outgoing,obstacles,count);
    if (r.visible[0] || !time.visible || count>128 || (count && !obstacles) || bounds.width<24 || bounds.height<12 ||
        !isfinite(bounds.x+bounds.y+bounds.width+bounds.height+primary.x+primary.y+primary.width+primary.height+time.width+time.height) ||
        primary.width<=0 || primary.height<=0 || time.width<=0 || time.height<=0) return r;
    DKMTLayoutRect occupied[132],status[2]; size_t n=0,k=0;
    for (size_t i=0;i<count;i++) occupied[n++]=obstacles[i];
    for (int i=1;i<=2;i++) if (r.visible[i]) { status[k++]=r.frames[i]; occupied[n++]=r.frames[i]; }
    occupied[n++]=primary;
    time.width=fmin(time.width,bounds.width-8); time.height=fmin(time.height,bounds.height-4);
    DKMTLayoutPosition resolved; DKMTLayoutRect frame;
    if (DKMTLayoutPlace(bounds,primary,time,outgoing,occupied,n,&frame,&resolved)) {
        r.frames[0]=frame; r.visible[0]=1; r.positions[0]=resolved; return r;
    }

    double space=outgoing ? primary.x-bounds.x-9 : bounds.x+bounds.width-primary.x-primary.width-9;
    if (space<time.width && space>=fmax(40,time.width*.72)) {
        DKMTLayoutItem small=time; small.width=space; small.position=side;
        if (DKMTLayoutPlace(bounds,primary,small,outgoing,occupied,n,&frame,&resolved)) {
            r.frames[0]=frame; r.visible[0]=1; r.positions[0]=resolved; return r;
        }
    }

    double xs[]={bounds.x+4,bounds.x+bounds.width-time.width-4};
    double ys[]={fmax(bounds.y+2,fmin(bounds.y+bounds.height-time.height-2,primary.y+(primary.height-time.height)/2)),bounds.y+bounds.height-time.height-2,bounds.y+2};
    for (int pass=0;pass<2;pass++) for (int y=0;y<3;y++) for (int j=0;j<2;j++) {
        frame=(DKMTLayoutRect){xs[outgoing ? j : 1-j],ys[y],time.width,time.height};
        if (DKMTLayoutFits(frame,bounds,pass ? status : occupied,pass ? k : n)) {
            r.frames[0]=frame; r.visible[0]=1; r.positions[0]=side; return r;
        }
    }

    if (k && bounds.width >= 80 && bounds.height >= 16) {
        double clockWidth = fmin(time.width, floor((bounds.width - 12) * .48));
        double reserved = clockWidth + 4;
        DKMTLayoutRect rest = bounds;
        rest.width -= reserved;
        if (outgoing) rest.x += reserved;
        frame = (DKMTLayoutRect){outgoing ? bounds.x + 4 : bounds.x + bounds.width - clockWidth - 4,
                                  ys[0], clockWidth, time.height};
        DKMTDecorationLayoutResult packed = DKMTComputeDecorationLayout(rest, bubble, hidden, recall, edit, outgoing, obstacles, count);
        if ((!recall.visible || (packed.visible[1] && DKMTLayoutFits(packed.frames[1], rest, NULL, 0))) &&
            (!edit.visible || (packed.visible[2] && DKMTLayoutFits(packed.frames[2], rest, NULL, 0)))) {
            packed.visible[0] = 1;
            packed.positions[0] = side;
            packed.frames[0] = frame;
            return packed;
        }
    }
    return r;
}

static inline int DKMTClockLane(DKMTLayoutRect bounds, DKMTLayoutRect content, DKMTLayoutRect primary,
    DKMTLayoutItem clock, int above, int outgoing, DKMTLayoutRect *frame) {
    if (!frame || !clock.visible || !isfinite(bounds.x+bounds.y+bounds.width+bounds.height+
        content.x+content.y+content.width+content.height+primary.x+primary.y+primary.width+primary.height+clock.width+clock.height) ||
        bounds.width<12 || bounds.height<=0 || content.width<=0 || content.height<=0 ||
        primary.width<=0 || primary.height<=0 || clock.width<=0 || clock.height<=0) return 0;
    double top=above ? bounds.y : content.y+content.height;
    double bottom=above ? content.y : bounds.y+bounds.height;
    if (bottom-top<clock.height+4 || top<bounds.y || bottom>bounds.y+bounds.height) return 0;
    double width=fmin(clock.width,bounds.width-8);
    double x=outgoing ? primary.x+primary.width-width : primary.x;
    DKMTLayoutRect candidate={fmax(bounds.x+4,fmin(x,bounds.x+bounds.width-width-4)),top+(bottom-top-clock.height)/2,width,clock.height};
    if (!DKMTLayoutFits(candidate,bounds,NULL,0) || DKMTLayoutIntersects(candidate,content)) return 0;
    *frame=candidate;
    return 1;
}
#endif
