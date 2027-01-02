/// v30 批8-B · 字体加载器纯函数回归（魔数校验 / 卸载）。
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/controller/font_loader.dart';

/// 构造「4 字节魔数 + 尾巴」的假字体字节。
Uint8List _withTag(List<int> tag) => Uint8List.fromList(<int>[
      ...tag,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
    ]);

void main() {
  group('OgLFontLoader.looksLikeFont（魔数校验）', () {
    test('TTF / OTTO / true / ttcf 通过', () {
      expect(OgLFontLoader.looksLikeFont(_withTag(<int>[0, 1, 0, 0])), isTrue);
      expect(
        OgLFontLoader.looksLikeFont(_withTag('OTTO'.codeUnits)),
        isTrue,
      );
      expect(
        OgLFontLoader.looksLikeFont(_withTag('true'.codeUnits)),
        isTrue,
      );
      expect(
        OgLFontLoader.looksLikeFont(_withTag('ttcf'.codeUnits)),
        isTrue,
      );
    });

    test('wOFF / wOF2 / HTML / 空 一律拒收（FT-03）', () {
      expect(
        OgLFontLoader.looksLikeFont(_withTag('wOFF'.codeUnits)),
        isFalse,
      );
      expect(
        OgLFontLoader.looksLikeFont(_withTag('wOF2'.codeUnits)),
        isFalse,
      );
      expect(
        OgLFontLoader.looksLikeFont(_withTag('<htm'.codeUnits)),
        isFalse,
      );
      expect(OgLFontLoader.looksLikeFont(Uint8List(0)), isFalse);
      expect(OgLFontLoader.looksLikeFont(Uint8List.fromList(<int>[0, 1])),
          isFalse);
    });
  });

  group('OgLFontLoader.forget（FT-06）', () {
    test('卸载后 isLoaded 为 false（可重新注册）', () {
      final OgLFontLoader loader = OgLFontLoader.instance;
      expect(loader.isLoaded('v30-test-font'), isFalse);
      loader.forget('v30-test-font');
      expect(loader.isLoaded('v30-test-font'), isFalse);
    });
  });
}
