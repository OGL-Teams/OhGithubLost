/// 展示层 · **共享元素（跨页组件变形）** 的成对性回归锁。
///
/// 背景：`Hero` 只有在「当前路由」与「目标路由」上**同时**存在同 tag 的实例
/// 时才会飞。此前项目只在首页包了 `OgLSharedTitle`、仓库页没包——单向 Hero
/// 是**死代码**：不报错、也永远不动，于是"共享元素"看起来"没实现"。
///
/// 这里用源码级断言把已知的共享 tag 前缀钉成"必须两侧都有"，避免再出现
/// 单向死代码。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _src(String relative) =>
    File('lib/surface/pages/$relative').readAsStringSync();

void main() {
  group('共享元素成对性', () {
    test('仓库标题 tag：首页与仓库页都必须使用', () {
      final String dashboard = _src('dashboard_page.dart');
      final String repo = _src('repo_page.dart');
      expect(dashboard.contains('ogLSharedTagRepoTitle'), isTrue,
          reason: '首页仓库行应把标题包成共享元素（来源侧）');
      expect(repo.contains('ogLSharedTagRepoTitle'), isTrue,
          reason: '仓库页标题应使用同一 tag（目标侧），否则 Hero 永不飞行');
    });

    test('仓库图标 tag：首页与仓库页都必须使用', () {
      final String dashboard = _src('dashboard_page.dart');
      final String repo = _src('repo_page.dart');
      expect(dashboard.contains('ogLSharedTagRepoIcon'), isTrue);
      expect(repo.contains('ogLSharedTagRepoIcon'), isTrue);
    });

    test('共享 tag 由函数生成（不写裸字符串，避免两侧拼写不一致）', () {
      // 裸字符串 tag 是"单向死代码"最常见的成因：两侧各写各的。
      expect(_src('dashboard_page.dart').contains("'ogl-repo"), isFalse,
          reason: '首页不应再出现裸 tag 字面量');
      expect(_src('repo_page.dart').contains("'ogl-repo"), isFalse,
          reason: '仓库页不应再出现裸 tag 字面量');
    });
  });
}
