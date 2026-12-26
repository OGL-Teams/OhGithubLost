/// 许可元数据一致性：`licenseId` / `licenseName` / `licenseUrl` 三者必须同源。
///
/// 历史事故：许可从 AGPL 换到 Apache-2.0 时常量名与值换了、URL 漏改，
/// 「查看许可」会把用户送到与实际许可无关的全文（见 project_info.dart 注释）。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/controller/format/project_info.dart';

void main() {
  test('许可标识、名称、地址三者一致（Apache-2.0 + NC-2.0 STRICT 附录）', () {
    // v28.12：许可 = Apache-2.0 全文 + No Claude 附录（NC-2.0 STRICT）。
    // SPDX 使用 LicenseRef- 前缀（含附加条款后不是 OSI 的 Apache-2.0 本身）。
    expect(OgLProjectInfo.licenseId, 'LicenseRef-Apache-2.0NC-2.0-STRICT');
    expect(OgLProjectInfo.licenseName, contains('Apache'));
    expect(OgLProjectInfo.licenseName, contains('No Claude'));
    // 上游 Apache-2.0 地址仍保留（用于标注基础许可条款的来源），
    // 但不再是「查看许可」的出口——那个出口读随包 LICENSE 并本地排版。
    expect(OgLProjectInfo.licenseUrl,
        'https://www.apache.org/licenses/LICENSE-2.0');
  });

  test('随包 LICENSE 含两部分（Apache-2.0 全文 + NC 附录）', () {
    final String lic = File('LICENSE').readAsStringSync();
    expect(lic, contains('Apache License'));
    expect(lic, contains('Version 2.0, January 2004'));
    expect(lic, contains('NC-2.0 STRICT ADDENDUM'));
    expect(lic, contains('STRICT NO CLAUDE EXCLUSION'));
    expect(lic, contains('LicenseRef-Apache-2.0NC-2.0-STRICT'));
    // 唯一有效文本必须随包：pubspec 的 assets 里要有 LICENSE。
    final String pub = File('pubspec.yaml').readAsStringSync();
    expect(pub, contains('    - LICENSE'));
  });

  test('仓库地址与发行信息为 https', () {
    expect(OgLProjectInfo.repositoryUrl, startsWith('https://'));
  });
}
