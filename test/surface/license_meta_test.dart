/// 许可元数据一致性：`licenseId` / `licenseName` / `licenseUrl` 三者必须同源。
///
/// 历史事故：许可从 AGPL 换到 Apache-2.0 时常量名与值换了、URL 漏改，
/// 「查看许可」会把用户送到与实际许可无关的全文（见 project_info.dart 注释）。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/controller/format/project_info.dart';

void main() {
  test('许可标识、名称、地址三者一致（Apache-2.0）', () {
    expect(OgLProjectInfo.licenseId, 'Apache-2.0');
    expect(OgLProjectInfo.licenseName, contains('Apache'));
    expect(OgLProjectInfo.licenseUrl,
        'https://www.apache.org/licenses/LICENSE-2.0');
  });

  test('仓库地址与发行信息为 https', () {
    expect(OgLProjectInfo.repositoryUrl, startsWith('https://'));
  });
}
