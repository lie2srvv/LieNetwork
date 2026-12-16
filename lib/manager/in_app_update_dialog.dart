import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fl_clash/manager/app_update_manager.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/desktop/privilege.dart' show windows;
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

enum UpdateStatus { idle, downloading, readyToRestart, installing, error }

class InAppUpdateDialog extends StatefulWidget {
  final AppUpdateInfo updateInfo;
  final Future<void> Function()? onExitForUpdate;
  final VoidCallback? onLater;

  const InAppUpdateDialog({
    super.key,
    required this.updateInfo,
    this.onExitForUpdate,
    this.onLater,
  });

  @override
  State<InAppUpdateDialog> createState() => _InAppUpdateDialogState();
}

class _InAppUpdateDialogState extends State<InAppUpdateDialog>
    with WidgetsBindingObserver {
  UpdateStatus _status = UpdateStatus.idle;
  double _progress = 0.0;
  String _downloadedSizeStr = '';
  String _totalSizeStr = '';
  String? _errorMessage;
  String? _downloadedFilePath;
  CancelToken? _cancelToken;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelToken?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && Platform.isAndroid) {
      final path = _downloadedFilePath;
      if (path != null &&
          File(path).existsSync() &&
          (_status == UpdateStatus.readyToRestart ||
              _status == UpdateStatus.error)) {
        unawaited(_installAndroidApk(path));
      }
    }
  }

  String _cleanNotes(String raw) {
    return raw
        .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
        .replaceAll('**', '')
        .replaceAll('__', '')
        .replaceAll('`', '')
        .replaceAll(RegExp(r'^\s*-\s+', multiLine: true), '• ')
        .trim();
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const suffixes = ['B', 'KB', 'MB', 'GB'];
    double size = bytes.toDouble();
    int unitIndex = 0;
    while (size >= 1024 && unitIndex < suffixes.length - 1) {
      size /= 1024;
      unitIndex++;
    }
    return '${size.toStringAsFixed(1)} ${suffixes[unitIndex]}';
  }

  Future<void> _startDownload() async {
    setState(() {
      _status = UpdateStatus.downloading;
      _progress = 0.0;
      _downloadedSizeStr = '';
      _totalSizeStr = '';
      _errorMessage = null;
    });

    final cancelToken = CancelToken();
    _cancelToken = cancelToken;

    try {
      final downloadUrl = widget.updateInfo.downloadUrl;
      final downloadDirPath = await appPath.updateDirPath;
      await Directory(downloadDirPath).create(recursive: true);

      final extension = Platform.isAndroid
          ? 'apk'
          : Platform.isWindows
          ? 'exe'
          : Platform.isLinux
          ? 'AppImage'
          : 'bin';
      final savePath = p.join(
        downloadDirPath,
        '$appName-update-${widget.updateInfo.version}.$extension',
      );

      final file = File(savePath);
      if (await file.exists()) {
        await file.delete();
      }

      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(minutes: 10),
        ),
      );
      await dio.download(
        downloadUrl,
        savePath,
        cancelToken: cancelToken,
        onReceiveProgress: (received, total) {
          if (!mounted || !identical(_cancelToken, cancelToken)) return;
          setState(() {
            if (total > 0) {
              _progress = received / total;
              _totalSizeStr = _formatBytes(total);
            }
            _downloadedSizeStr = _formatBytes(received);
          });
        },
      );

      if (!mounted) return;
      _downloadedFilePath = savePath;
      setState(() {
        _status = UpdateStatus.readyToRestart;
        _progress = 1.0;
      });

      if (Platform.isAndroid) {
        await _installAndroidApk(savePath);
      }
    } catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) {
        if (mounted && identical(_cancelToken, cancelToken)) {
          setState(() {
            _status = UpdateStatus.idle;
            _progress = 0.0;
            _downloadedSizeStr = '';
            _totalSizeStr = '';
          });
        }
        return;
      }
      if (!mounted) return;
      final loc = context.appLocalizations;
      setState(() {
        _status = UpdateStatus.error;
        _errorMessage = '${loc.updateDownloadFailed}\n${compactError(e)}';
      });
    } finally {
      if (identical(_cancelToken, cancelToken)) {
        _cancelToken = null;
      }
    }
  }

  void _cancelDownload() {
    final cancelToken = _cancelToken;
    _cancelToken = null;
    cancelToken?.cancel();
    if (!mounted) return;
    setState(() {
      _status = UpdateStatus.idle;
      _progress = 0.0;
      _downloadedSizeStr = '';
      _totalSizeStr = '';
    });
  }

  Future<void> _installAndroidApk(String filePath) async {
    if (!mounted) return;
    setState(() {
      _status = UpdateStatus.installing;
      _errorMessage = null;
    });
    try {
      final status = await app?.installPackage(filePath);
      if (!mounted) return;
      if (status != null && packageInstallFailed(status)) {
        setState(() {
          _status = UpdateStatus.readyToRestart;
          _errorMessage = context.appLocalizations.updateInstallFailed;
        });
      } else {
        setState(() {
          _status = UpdateStatus.readyToRestart;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _status = UpdateStatus.readyToRestart;
        _errorMessage = context.appLocalizations.updateInstallFailed;
      });
    }
  }

  Future<void> _applyDesktopUpdateAndRestart() async {
    final filePath = _downloadedFilePath;
    if (filePath == null || !File(filePath).existsSync()) {
      if (!mounted) return;
      setState(() {
        _status = UpdateStatus.error;
        _errorMessage = context.appLocalizations.updateInstallFailed;
      });
      return;
    }

    setState(() {
      _status = UpdateStatus.installing;
      _errorMessage = null;
    });
    final loc = context.appLocalizations;

    if (Platform.isLinux) {
      try {
        await Process.run('chmod', ['+x', filePath]);

        final envAppImage = Platform.environment['APPIMAGE'];
        if (envAppImage != null && envAppImage.isNotEmpty) {
          final target = File(envAppImage);
          final backup = File('${target.path}.old');
          if (backup.existsSync()) {
            backup.deleteSync();
          }
          await target.rename(backup.path);
          await File(filePath).copy(target.path);
          await Process.run('chmod', ['+x', target.path]);
          if (backup.existsSync()) {
            try {
              backup.deleteSync();
            } catch (_) {}
          }

          await Process.start(target.path, [], mode: ProcessStartMode.detached);
        } else {
          await Process.start(filePath, [], mode: ProcessStartMode.detached);
        }

        exit(0);
      } catch (e) {
        if (mounted) {
          setState(() {
            _status = UpdateStatus.error;
            _errorMessage = '${loc.updateInstallFailed}\n$e';
          });
        }
      }
    } else if (Platform.isWindows) {
      final started = await windows?.runas(
        filePath,
        windowsUpdateArguments(pid),
      );
      if (started == null) {
        if (mounted) {
          setState(() {
            _status = UpdateStatus.error;
            _errorMessage = loc.updateInstallFailed;
          });
        }
        return;
      }
      await _exitForUpdate();
    } else {
      if (mounted) {
        setState(() {
          _status = UpdateStatus.error;
          _errorMessage = loc.updateInstallFailed;
        });
      }
    }
  }

  Future<void> _exitForUpdate() async {
    final onExit = widget.onExitForUpdate;
    if (onExit != null) {
      unawaited(onExit());
    }
    await Future<void>.delayed(const Duration(seconds: 4));
    exit(0);
  }

  void _handleLater() {
    widget.onLater?.call();
    Navigator.of(context).pop();
  }

  void _handleMainAction() {
    switch (_status) {
      case UpdateStatus.idle:
        unawaited(_startDownload());
      case UpdateStatus.readyToRestart:
        final path = _downloadedFilePath;
        if (path == null || !File(path).existsSync()) {
          unawaited(_startDownload());
        } else if (Platform.isAndroid) {
          unawaited(_installAndroidApk(path));
        } else {
          unawaited(_applyDesktopUpdateAndRestart());
        }
      case UpdateStatus.error:
        final path = _downloadedFilePath;
        if (path != null && File(path).existsSync()) {
          if (Platform.isAndroid) {
            unawaited(_installAndroidApk(path));
          } else {
            unawaited(_applyDesktopUpdateAndRestart());
          }
        } else {
          unawaited(_startDownload());
        }
      case UpdateStatus.downloading:
      case UpdateStatus.installing:
        break;
    }
  }

  Widget _buildHeader(BuildContext context) {
    final colorScheme = context.colorScheme;
    final loc = context.appLocalizations;
    return Row(
      children: [
        DecoratedBox(
          decoration: ShapeDecoration(
            color: colorScheme.primaryContainer,
            shape: const CircleBorder(),
          ),
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: GlyphIcon(
                AppGlyphs.cloudDownload,
                size: 24,
                color: colorScheme.onPrimaryContainer,
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                loc.newVersionAvailable(widget.updateInfo.version),
                style: AppTextStyle.headline
                    .of(context, emphasized: true)
                    .copyWith(color: colorScheme.onSurface),
              ),
              const SizedBox(height: 2),
              Text(
                '$appName ${widget.updateInfo.version}',
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildReleaseNotes(BuildContext context, String notes) {
    final colorScheme = context.colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: SurfaceLevel.inset.colorOf(colorScheme),
        shape: AppShape.md,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: SelectionArea(
          child: Text(
            _cleanNotes(notes),
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: colorScheme.onSurface, height: 1.45),
          ),
        ),
      ),
    );
  }

  Widget _buildProgress(BuildContext context) {
    final colorScheme = context.colorScheme;
    final loc = context.appLocalizations;
    final sizeText = _totalSizeStr.isNotEmpty
        ? '$_downloadedSizeStr / $_totalSizeStr'
        : _downloadedSizeStr;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LinearProgressIndicator(
          value: _progress > 0 ? _progress : null,
          minHeight: 6,
          backgroundColor: colorScheme.primary.opacity15,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Text(
              _progress > 0
                  ? '${(_progress * 100).toStringAsFixed(0)}%'
                  : loc.downloadingUpdate,
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: colorScheme.primary),
            ),
            const Spacer(),
            if (sizeText.isNotEmpty)
              Text(
                sizeText,
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildReady(BuildContext context) {
    final colorScheme = context.colorScheme;
    final loc = context.appLocalizations;
    final hasError = _errorMessage != null;
    final foreground = hasError
        ? colorScheme.onErrorContainer
        : colorScheme.onSuccessContainer;
    final background = hasError
        ? colorScheme.errorContainer
        : colorScheme.successContainer;
    return DecoratedBox(
      decoration: ShapeDecoration(color: background, shape: AppShape.md),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlyphIcon(
              hasError ? AppGlyphs.warning : AppGlyphs.checkCircle,
              size: 22,
              color: foreground,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _errorMessage ??
                    (Platform.isAndroid
                        ? loc.updateReadyTip
                        : '${loc.updateReady}\n${loc.updateRestartTip}'),
                style: AppTextStyle.footnote
                    .of(context, emphasized: true)
                    .copyWith(color: foreground, height: 1.4),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInstalling(BuildContext context) {
    final loc = context.appLocalizations;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          const ActivityIndicator(size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              Platform.isAndroid ? loc.installUpdate : loc.updateRestartTip,
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: context.colorScheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError(BuildContext context) {
    final colorScheme = context.colorScheme;
    final loc = context.appLocalizations;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colorScheme.errorContainer,
        shape: AppShape.md,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlyphIcon(
              AppGlyphs.error,
              size: 22,
              color: colorScheme.onErrorContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _errorMessage ?? loc.updateFailed,
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: colorScheme.onErrorContainer, height: 1.4),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final loc = context.appLocalizations;
    final media = MediaQuery.of(context);
    final notes = widget.updateInfo.releaseNotes;
    final busy =
        _status == UpdateStatus.downloading ||
        _status == UpdateStatus.installing;

    final primaryLabel = switch (_status) {
      UpdateStatus.idle => loc.updateNow,
      UpdateStatus.downloading => loc.downloadingUpdate,
      UpdateStatus.readyToRestart => loc.installUpdate,
      UpdateStatus.installing => loc.installUpdate,
      UpdateStatus.error => loc.retry,
    };
    final secondaryLabel = _status == UpdateStatus.downloading
        ? loc.cancel
        : loc.updateLater;
    final onSecondary = _status == UpdateStatus.downloading
        ? _cancelDownload
        : _status == UpdateStatus.installing
        ? null
        : _handleLater;

    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(context),
        if (notes != null &&
            notes.isNotEmpty &&
            _status == UpdateStatus.idle) ...[
          const SizedBox(height: 18),
          _buildReleaseNotes(context, notes),
        ],
        if (_status == UpdateStatus.downloading) ...[
          const SizedBox(height: 20),
          _buildProgress(context),
        ],
        if (_status == UpdateStatus.readyToRestart) ...[
          const SizedBox(height: 20),
          _buildReady(context),
        ],
        if (_status == UpdateStatus.installing) ...[
          const SizedBox(height: 20),
          _buildInstalling(context),
        ],
        if (_status == UpdateStatus.error) ...[
          const SizedBox(height: 20),
          _buildError(context),
        ],
      ],
    );

    return AnimatedPadding(
      padding:
          media.viewInsets +
          const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      duration: Duration.zero,
      child: MediaQuery.removeViewInsets(
        context: context,
        removeLeft: true,
        removeTop: true,
        removeRight: true,
        removeBottom: true,
        child: Align(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Surface(
              color: SurfaceLevel.floatingOf(colorScheme).colorOf(colorScheme),
              shape: AppShape.all(AppCorner.xxl),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(22, 22, 22, 12),
                      child: body,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextButton(
                            onPressed: onSecondary,
                            child: Text(secondaryLabel),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: busy ? null : _handleMainAction,
                            child: Text(primaryLabel),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
