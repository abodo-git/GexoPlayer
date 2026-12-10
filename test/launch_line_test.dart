import 'package:flutter_test/flutter_test.dart';
import 'package:gexoplayer/core/launch_line.dart';

/// The first line of the log is the one a report is checked against, so what it
/// carries is worth pinning: the platform, the arguments the app was launched
/// with, and the log's own path.
void main() {
  test('the launch line names the platform, the arguments and the log', () {
    final line = gxLaunchLine(
      os: 'windows',
      osVersion: 'Windows 11 Pro 10.0.26100',
      args: ['C:\\Music\\a.mp3'],
      logPath: 'C:\\Users\\me\\AppData\\Roaming\\gexoplayer\\gexoplayer.log',
    );
    expect(line, startsWith('start windows Windows 11 Pro 10.0.26100'));
    expect(line, contains('args=[C:\\Music\\a.mp3]'));
    expect(line, contains('log=C:\\Users\\me\\AppData\\Roaming'));
    expect(line, endsWith('gexoplayer.log'));
  });

  test('a run with no arguments still says so', () {
    final line = gxLaunchLine(
      os: 'android',
      osVersion: 'Android 14',
      args: const [],
      logPath: '/data/user/0/x/files/gexoplayer.log',
    );
    expect(line, contains('args=[]'));
  });

  test('nothing in the line claims an app version it cannot know', () {
    // The file explains why: no build-time constant and no package_info
    // plugin. If one is ever added, this test is the place that says the line
    // should carry it, rather than a reader wondering why it does not.
    final line = gxLaunchLine(
      os: 'linux',
      osVersion: 'Linux 6.1',
      args: const [],
      logPath: '/tmp/gexoplayer.log',
    );
    expect(line, isNot(contains('version=')));
    expect(line, isNot(matches(RegExp(r'\d+\.\d+\.\d+'))));
  });
}
