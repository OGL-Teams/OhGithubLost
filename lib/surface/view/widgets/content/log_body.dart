/// L3 展示级 · 长文本（日志 / 补丁 / 大段输出）的**分块虚拟化**渲染件。
///
/// ## 为什么不用 `SelectableText` 直接塞整份文本
/// Actions 的运行日志动辄上万行：一次性交给 `SelectableText` 会**把每一行都排版一遍**
/// ——展开即卡几秒，滚动也掉帧。本控件把文本按行切块（默认每块 120 行），
/// 交给 `ListView.builder` **按需构建**：只有视口附近的块会排版，长日志秒开。
///
/// 取舍：行内选择仍然可用（每块是独立的 `SelectionArea`），
/// 但跨块连续选择不像单一大文本那样自然——换来的是**打开与滚动不再卡**。
///
/// ## 查找（`query` / `jumpToken`）
/// - `query` 非空时按大小写不敏感扫描**当前文本**，命中片段以 `highlight`
///   背景渲染（按块内切片，不引入全文富文本）；
/// - `jumpToken` 变化时把**第 N 处命中**滚进可视区（N = `jumpToken` 的值）；
///   token 变化才滚动（同一处不重复跳），由调用方维护当前序号。
library;

import 'package:flutter/material.dart';

import '../../motion/animations.dart';
import '../../theme.dart';
import '../../tokens/og_l_font.dart';

/// 分块日志体。
class OgLLogBody extends StatefulWidget {
  /// 创建。
  const OgLLogBody({
    required this.text,
    this.chunkLines = 120,
    this.query = '',
    this.jumpToken = 0,
    this.jumpIndex = 0,
    this.highlightColor,
    super.key,
  });

  /// 完整文本（可能很大）。
  final String text;

  /// 每块行数（越小越省内存、越长滚动越顺）。
  final int chunkLines;

  /// 查找关键词（空 = 不查找不高亮；大小写不敏感）。
  final String query;

  /// 跳转令牌（nonce）：值变化时触发一次滚动（与命中序号解耦）。
  final int jumpToken;

  /// 本次要滚到的命中序号（1 起，**本 body 局部**）。>0 时优先用它；
  /// 0 时沿用旧语义 `jumpToken - 1`（兼容旧调用）。
  final int jumpIndex;

  /// 命中高亮背景（缺省取 `secondaryContainer`）。
  final Color? highlightColor;

  @override
  State<OgLLogBody> createState() => _OgLLogBodyState();
}

class _OgLLogBodyState extends State<OgLLogBody> {
  List<String> _chunks = const <String>[];
  final ScrollController _scroll = ScrollController();

  /// 命中偏移列表（全文，按出现顺序）。
  List<int> _hits = const <int>[];
  int _queryLen = 0;

  /// 每块首字符在全文中的偏移（含块间 `\n`）。预热一次，_chunkText 变 O(1)。
  List<int> _chunkStarts = const <int>[0];

  /// 每个命中所在的行号（_rebuild 扫描时顺带算），_jump 直接取。
  List<int> _hitLines = const <int>[];

  @override
  void initState() {
    super.initState();
    _rebuild();
  }

  @override
  void didUpdateWidget(covariant OgLLogBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.chunkLines != widget.chunkLines ||
        oldWidget.query != widget.query) {
      _rebuild();
    }
    // 跳转令牌变化 → 滚到第 N 处命中（在下一帧布局完成后量位置）。
    if (oldWidget.jumpToken != widget.jumpToken) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _jump());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// 切片（O(n) 一次；相比"每帧排版全部行"便宜得多）+ 查找扫描。
  void _rebuild() {
    final List<String> lines = widget.text.split('\n');
    final int size = widget.chunkLines <= 0 ? 120 : widget.chunkLines;
    final List<String> chunks = <String>[];
    for (int start = 0; start < lines.length; start += size) {
      final int end =
          (start + size) < lines.length ? start + size : lines.length;
      chunks.add(lines.sublist(start, end).join('\n'));
    }
    _chunks = chunks.isEmpty ? const <String>[''] : chunks;
    // ★ 预计算每块起始偏移：此前 _chunkText 每次对可见块都 for 循环累加
    //   前面所有块的长度（O(可见块 × 总块数)），块多时滚动掉帧。
    final List<int> starts = <int>[];
    int off = 0;
    for (final String c in _chunks) {
      starts.add(off);
      off += c.length + 1; // +1 是块间换行
    }
    _chunkStarts = starts;
    // 查找扫描（只对当前 job 的文本；O(n)，输入防抖由页面负责）。
    final String needle = widget.query.toLowerCase();
    if (needle.isEmpty) {
      _hits = const <int>[];
      _hitLines = const <int>[];
      _queryLen = 0;
      return;
    }
    final String hay = widget.text.toLowerCase();
    final List<int> hits = <int>[];
    var cursor = 0;
    while (cursor <= hay.length - needle.length) {
      final int hit = hay.indexOf(needle, cursor);
      if (hit < 0) {
        break;
      }
      hits.add(hit);
      cursor = hit + needle.length;
    }
    _hits = hits;
    _queryLen = needle.length;
    // ★ 顺带算每个命中的行号（一次 O(n) 扫描）：此前 _jump 每次跳转都要
    //   `text.substring(0, hit).split('\n')` —— 整段字符串拷贝 + 拆分。
    final List<int> hitLines = <int>[];
    int lineNo = 0;
    int scanFrom = 0;
    final String text = widget.text;
    for (final int h in hits) {
      for (int i = scanFrom; i < h && i < text.length; i++) {
        if (text.codeUnitAt(i) == 0x0A) {
          lineNo++;
        }
      }
      scanFrom = h;
      hitLines.add(lineNo);
    }
    _hitLines = hitLines;
  }

  /// 把本次目标命中滚进可视区（粗定位：按命中所在块的估计高度）。
  void _jump() {
    if (!mounted) {
      return;
    }
    // ★ 5批A P1-1：jumpIndex 为 0 表示「不在本 job」——不得回退旧语义，
    //   否则非目标 job 会被错误滚动。
    final int index = widget.jumpIndex - 1;
    if (index < 0 || index >= _hits.length || !_scroll.hasClients) {
      return;
    }
    // 行高跟随字号令牌（等宽 monoSm × 1.4），不再写死 16.8。
    const double kLineHeight = OgLFont.monoSm * 1.4;
    final int size = widget.chunkLines <= 0 ? 120 : widget.chunkLines;
    // ★ 行号已在 _rebuild 里预计算，O(1) 取（此前每次跳转 substring+split 整段）。
    final int lineIndex = index < _hitLines.length ? _hitLines[index] : 0;
    final int block = lineIndex ~/ size;
    final int lineInBlock = lineIndex % size;
    final double target =
        block * size * kLineHeight + lineInBlock * kLineHeight;
    _scroll.animateTo(
      target.clamp(0.0, _scroll.position.maxScrollExtent),
      duration: OgLAnim.medium(context),
      curve: OgLAnim.curve(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color hl =
        widget.highlightColor ?? theme.colorScheme.secondaryContainer;
    return ListView.builder(
      controller: _scroll,
      // 关闭"自动加 RepaintBoundary"以外的花活：列表项本身已带绘制边界。
      padding: EdgeInsets.zero,
      itemCount: _chunks.length,
      itemBuilder: (BuildContext context, int index) => SelectionArea(
        child: _chunkText(index, theme, hl),
      ),
    );
  }

  /// 单块内容：无查找 → 纯文本（原路径，零额外成本）；
  /// 有查找 → 命中切片富文本（只在本块内切，成本 O(块长)）。
  Widget _chunkText(int index, ThemeData theme, Color hl) {
    final String chunk = _chunks[index];
    if (_hits.isEmpty) {
      return Text(
        chunk,
        style: const TextStyle(
          fontFamily: kOglMonoFamily,
          fontSize: OgLFont.monoSm,
          height: 1.4,
        ),
      );
    }
    // 本块的字符区间：直接取预计算表（O(1)）。
    final int blockStart =
        index < _chunkStarts.length ? _chunkStarts[index] : 0;
    final int blockEnd = blockStart + chunk.length;
    final TextStyle base = const TextStyle(
      fontFamily: kOglMonoFamily,
      fontSize: OgLFont.monoSm,
      height: 1.4,
    );
    final TextStyle hlStyle = base.copyWith(backgroundColor: hl);
    final List<InlineSpan> spans = <InlineSpan>[];
    var cursor = blockStart;
    // ★ _hits 升序：二分找本块第一个可能命中的下标。此前每块都从头
    //   continue 到 blockStart，命中数万条时滚动是 O(命中 × 可见块)。
    int lo = 0;
    int hi = _hits.length;
    while (lo < hi) {
      final int mid = (lo + hi) >> 1;
      if (_hits[mid] + _queryLen <= blockStart) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    for (int i = lo; i < _hits.length; i++) {
      final int hit = _hits[i];
      if (hit >= blockEnd) {
        break;
      }
      final int from = hit < blockStart ? blockStart : hit;
      final int to = (hit + _queryLen) > blockEnd ? blockEnd : hit + _queryLen;
      if (from > cursor) {
        spans.add(TextSpan(
            text: chunk.substring(cursor - blockStart, from - blockStart)));
      }
      spans.add(TextSpan(
        text: chunk.substring(from - blockStart, to - blockStart),
        style: hlStyle,
      ));
      cursor = to;
    }
    if (cursor < blockEnd) {
      spans.add(TextSpan(text: chunk.substring(cursor - blockStart)));
    }
    // ★ 3批A P1-2：Text.rich 合并默认样式并应用 textScaler（RichText 两者都丢）。
    return Text.rich(
      TextSpan(
        children: spans,
        style: base.copyWith(color: theme.colorScheme.onSurface),
      ),
    );
  }
}
