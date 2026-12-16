import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const IStyleApp());
}

const Color ink = Color(0xFF111322);
const Color violet = Color(0xFF8B70FF);
const Color cyan = Color(0xFF61DDF2);

class IStyleApp extends StatelessWidget {
  const IStyleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'iStyle Studio',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: ink,
        colorScheme: ColorScheme.fromSeed(
          seedColor: violet,
          brightness: Brightness.dark,
        ),
        fontFamily: 'Roboto',
      ),
      home: const StudioHome(),
    );
  }
}

class StudioHome extends StatefulWidget {
  const StudioHome({super.key});

  @override
  State<StudioHome> createState() => _StudioHomeState();
}

class _StudioHomeState extends State<StudioHome> {
  static const MethodChannel _nativeChannel =
      MethodChannel('com.istyle.studio/native_bridge');

  final ImagePicker _picker = ImagePicker();

  int tab = 0;
  int mood = 0;
  int theme = 0;
  bool animate = true;
  bool powerSave = true;
  double speed = 0.55;

  Uint8List? _selectedImageBytes;
  Uint8List? _editedImageBytes;
  double _brightness = 1.0;
  double _contrast = 1.0;
  bool _flipHorizontal = false;
  bool _hasUnsavedChanges = false;
  bool _isBusy = false;
  bool _isOnline = true;

  final List<String> moods = ['لطيف', 'عصبي', 'شرس', 'هادئ', 'راقص'];
  final List<String> themes = ['فضائي', 'مخترق', 'ملعب', 'كرتوني', 'فاخر'];
  final List<Color> colors = [
    violet,
    const Color(0xFF32D583),
    const Color(0xFF4EA1FF),
    const Color(0xFFFF8BB5),
    const Color(0xFFFFB547),
  ];

  @override
  void initState() {
    super.initState();
    _loadPrefs();
    _refreshConnectivity();
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        mood = (prefs.getInt('mood') ?? 0).clamp(0, moods.length - 1);
        theme = (prefs.getInt('theme') ?? 0).clamp(0, colors.length - 1);
        animate = prefs.getBool('animate') ?? true;
        powerSave = prefs.getBool('powerSave') ?? true;
        speed = (prefs.getDouble('speed') ?? 0.55).clamp(0.0, 1.0);
      });
    } catch (_) {
      // تجاهل أخطاء التخزين الأولي بأمان
    }
  }

  Future<void> _savePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('mood', mood);
      await prefs.setInt('theme', theme);
      await prefs.setBool('animate', animate);
      await prefs.setBool('powerSave', powerSave);
      await prefs.setDouble('speed', speed);
    } catch (_) {
      // تجاهل أخطاء الحفظ الأولي بأمان
    }
  }

  Future<void> _refreshConnectivity() async {
    try {
      final res = await Connectivity().checkConnectivity();
      if (!mounted) return;
      setState(() {
        _isOnline = res.any((r) => r != ConnectivityResult.none);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isOnline = false);
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    setState(() => _isBusy = true);
    try {
      if (source == ImageSource.camera) {
        final status = await Permission.camera.request();
        if (!status.isGranted) {
          if (!mounted) return;
          _showPermissionDialog(
            'صلاحية الكاميرا مطلوبة',
            'تم رفض إذن الكاميرا. يمكنك السماح بالوصول إلى الكاميرا من إعدادات التطبيق.',
          );
          return;
        }
      }

      final XFile? file = await _picker.pickImage(
        source: source,
        imageQuality: 95,
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _selectedImageBytes = bytes;
        _editedImageBytes = bytes;
        _brightness = 1.0;
        _contrast = 1.0;
        _flipHorizontal = false;
        _hasUnsavedChanges = false;
        tab = 1;
      });
      _message(
        source == ImageSource.camera
            ? 'تم التقاط الصورة من الكاميرا.'
            : 'تم اختيار الصورة من المعرض.',
      );
    } on PlatformException catch (e) {
      _message('تعذر الوصول للوسائط: ${e.message ?? 'خطأ في النظام'}');
    } catch (e) {
      _message('حدث خطأ أثناء تحميل الصورة: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _applyImageAdjustments() async {
    final base = _selectedImageBytes;
    if (base == null) return;

    setState(() => _isBusy = true);
    try {
      final decoded = img.decodeImage(base);
      if (decoded == null) {
        _message('تعذر فك ترميز الصورة.');
        return;
      }

      img.Image work = img.Image.from(decoded);
      if (_flipHorizontal) {
        work = img.flipHorizontal(work);
      }
      if (_brightness != 1.0 || _contrast != 1.0) {
        for (final px in work) {
          double r = px.r / 255.0;
          double g = px.g / 255.0;
          double b = px.b / 255.0;

          r = (((r * _brightness) - 0.5) * _contrast) + 0.5;
          g = (((g * _brightness) - 0.5) * _contrast) + 0.5;
          b = (((b * _brightness) - 0.5) * _contrast) + 0.5;

          px.r = (r.clamp(0.0, 1.0) * 255.0).round();
          px.g = (g.clamp(0.0, 1.0) * 255.0).round();
          px.b = (b.clamp(0.0, 1.0) * 255.0).round();
        }
      }

      final encoded = Uint8List.fromList(img.encodePng(work));
      if (!mounted) return;
      setState(() {
        _editedImageBytes = encoded;
        _hasUnsavedChanges = true;
      });
    } catch (e) {
      _message('فشل تطبيق التعديل: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<File?> _writeTempPng(Uint8List bytes, String name) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/$name');
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  Future<void> _saveImageToGallery() async {
    final bytes = _editedImageBytes ?? _selectedImageBytes;
    if (bytes == null) {
      _message('اختر صورة أو التقط واحدة أولاً لحفظها في المعرض.');
      return;
    }

    setState(() => _isBusy = true);
    try {
      final fileName = 'istyle_${DateTime.now().millisecondsSinceEpoch}.png';
      final tempFile = await _writeTempPng(bytes, fileName);
      if (tempFile == null) {
        _message('تعذر إنشاء الملف المؤقت للحفظ.');
        return;
      }

      final uri = await _nativeChannel.invokeMethod<String>(
        'saveImageToGallery',
        {
          'filePath': tempFile.path,
          'displayName': fileName,
        },
      );

      if (!mounted) return;
      if (uri != null && uri.isNotEmpty) {
        setState(() => _hasUnsavedChanges = false);
        _message('تم حفظ الصورة في المعرض (Pictures/iStyleStudio).');
      } else {
        _message('تعذر تأكيد الحفظ في المعرض.');
      }
    } on PlatformException catch (e) {
      _message('فشل حفظ الصورة: ${e.message ?? 'خطأ في النظام'}');
    } catch (e) {
      _message('حدث خطأ أثناء الحفظ: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _shareImage() async {
    final bytes = _editedImageBytes ?? _selectedImageBytes;
    if (bytes == null) {
      _message('لا توجد صورة لمشاركتها حالياً.');
      return;
    }

    setState(() => _isBusy = true);
    try {
      final fileName = 'share_istyle_${DateTime.now().millisecondsSinceEpoch}.png';
      final file = await _writeTempPng(bytes, fileName);
      if (file == null) {
        _message('تعذر تجهيز ملف المشاركة.');
        return;
      }

      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'image/png')],
        text: 'تم التعديل عبر iStyle Studio',
      );
    } catch (e) {
      _message('تعذر فتح قائمة المشاركة: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _openAppSettingsNative() async {
    try {
      await _nativeChannel.invokeMethod<bool>('openAppSettings');
    } catch (_) {
      await openAppSettings();
    }
  }

  void _showPermissionDialog(String title, String body) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                _openAppSettingsNative();
              },
              child: const Text('فتح الإعدادات'),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _handleBackPress() async {
    if (_isBusy) {
      _message('يرجى انتظار انتهاء العملية الجارية.');
      return false;
    }

    if (_hasUnsavedChanges) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('تعديلات غير محفوظة'),
            content: const Text(
              'لديك تعديلات على الصورة لم تُحفظ بعد. هل تريد المتابعة؟',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('البقاء'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('متابعة'),
              ),
            ],
          ),
        ),
      );
      if (discard != true) return false;
      setState(() {
        _hasUnsavedChanges = false;
        _selectedImageBytes = null;
        _editedImageBytes = null;
      });
      return false;
    }

    if (tab != 0) {
      setState(() => tab = 0);
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final activeAccent = colors[theme];
    final pages = [_home(activeAccent), _studio(activeAccent), _themes(), _settings()];

    return Directionality(
      textDirection: TextDirection.rtl,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          final shouldExit = await _handleBackPress();
          if (shouldExit && context.mounted) {
            SystemNavigator.pop();
          }
        },
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            title: const Text('iStyle Studio'),
            actions: [
              IconButton(
                tooltip: 'حالة الاتصال',
                icon: Icon(
                  _isOnline ? Icons.wifi : Icons.wifi_off,
                  color: _isOnline ? cyan : Colors.amber,
                ),
                onPressed: () async {
                  await _refreshConnectivity();
                  _message(
                    _isOnline
                        ? 'الاتصال بالإنترنت متاح.'
                        : 'لا يوجد اتصال بالإنترنت حالياً؛ التعديل والحفظ المحلي يعملان.',
                  );
                },
              ),
              IconButton(
                tooltip: 'إعدادات النظام للتطبيق',
                icon: const Icon(Icons.settings),
                onPressed: _openAppSettingsNative,
              ),
            ],
          ),
          body: SafeArea(
            child: _isBusy
                ? const Center(child: CircularProgressIndicator())
                : pages[tab],
          ),
          bottomNavigationBar: NavigationBar(
            backgroundColor: const Color(0xFF191B2D),
            indicatorColor: activeAccent.withValues(alpha: 0.22),
            selectedIndex: tab,
            onDestinationSelected: (v) => setState(() => tab = v),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home_rounded), label: 'الرئيسية'),
              NavigationDestination(icon: Icon(Icons.auto_awesome), label: 'الاستوديو'),
              NavigationDestination(icon: Icon(Icons.palette_rounded), label: 'القوالب'),
              NavigationDestination(icon: Icon(Icons.tune_rounded), label: 'الإعدادات'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _home(Color accent) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'iStyle Studio',
                      style: TextStyle(fontSize: 27, fontWeight: FontWeight.w900),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'اصنع شكل هاتفك بطريقتك',
                      style: TextStyle(color: Colors.white60),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(Icons.auto_awesome, color: accent),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            height: 290,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: const LinearGradient(
                colors: [Color(0xFF30275D), Color(0xFF171D37), Color(0xFF123D50)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Stack(
              children: [
                Positioned(
                  top: 18,
                  right: 18,
                  child: Text(
                    'معاينة تفاعلية • ${themes[theme]}',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.85)),
                  ),
                ),
                Center(
                  child: Container(
                    width: 174,
                    height: 224,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF101321),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: Colors.white24, width: 2),
                      boxShadow: [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.3),
                          blurRadius: 30,
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        const Text(
                          '9:41',
                          style: TextStyle(fontSize: 32, fontWeight: FontWeight.w300),
                        ),
                        const Text(
                          'الأربعاء • 16 ديسمبر',
                          style: TextStyle(fontSize: 9, color: Colors.white60),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          height: 82,
                          child: SpiderPreview(
                            mood: mood,
                            animate: animate && !powerSave,
                            speed: speed,
                          ),
                        ),
                        const Spacer(),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _miniIcon(Icons.camera_alt, cyan, () => _pickImage(ImageSource.camera)),
                            _miniIcon(Icons.photo_library, Colors.pinkAccent, () => _pickImage(ImageSource.gallery)),
                            _miniIcon(Icons.save, Colors.greenAccent, _saveImageToGallery),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  bottom: 14,
                  left: 14,
                  right: 14,
                  child: Row(
                    children: [
                      _pill('العنكبوت: ${moods[mood]}', Icons.pets),
                      const Spacer(),
                      _pill('بطارية ${powerSave ? 'توفير' : 'عادي'}', Icons.battery_5_bar),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'إجراءات سريعة حقيقية',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.65,
            children: [
              _actionCard(
                'الكاميرا',
                'التقاط صورة حقيقية',
                Icons.camera_alt,
                () => _pickImage(ImageSource.camera),
              ),
              _actionCard(
                'المعرض',
                'اختيار صورة من الهاتف',
                Icons.photo_library,
                () => _pickImage(ImageSource.gallery),
              ),
              _actionCard(
                'الشخصيات والحركة',
                'تحكم في الاستوديو',
                Icons.pets,
                () => setState(() => tab = 1),
              ),
              _actionCard(
                'القوالب',
                'اختر نمط الألوان',
                Icons.palette_rounded,
                () => setState(() => tab = 2),
              ),
            ],
          ),
        ],
      );

  Widget _studio(Color accent) {
    final activeBytes = _editedImageBytes ?? _selectedImageBytes;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'استوديو التخصيص والتعديل',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        const Text(
          'تحكم بالشخصية أو عدّل صورة حقيقية واحفظها وشاركها.',
          style: TextStyle(color: Colors.white60),
        ),
        const SizedBox(height: 16),
        Container(
          height: 210,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            color: const Color(0xFF1A1D30),
            border: Border.all(color: Colors.white12),
          ),
          child: activeBytes != null
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: Image.memory(activeBytes, fit: BoxFit.contain),
                )
              : SpiderPreview(
                  mood: mood,
                  animate: animate && !powerSave,
                  speed: speed,
                ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _pickImage(ImageSource.camera),
                icon: const Icon(Icons.camera_alt),
                label: const Text('كاميرا'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _pickImage(ImageSource.gallery),
                icon: const Icon(Icons.photo_library),
                label: const Text('معرض'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: activeBytes != null ? _saveImageToGallery : null,
                icon: const Icon(Icons.save),
                label: const Text('حفظ'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'مشاركة',
              onPressed: activeBytes != null ? _shareImage : null,
              icon: const Icon(Icons.share),
            ),
          ],
        ),
        if (activeBytes != null) ...[
          const SizedBox(height: 14),
          const Text('السطوع'),
          Slider(
            value: _brightness,
            min: 0.5,
            max: 1.5,
            onChanged: (v) => setState(() => _brightness = v),
            onChangeEnd: (_) => _applyImageAdjustments(),
          ),
          const Text('التباين'),
          Slider(
            value: _contrast,
            min: 0.5,
            max: 1.5,
            onChanged: (v) => setState(() => _contrast = v),
            onChangeEnd: (_) => _applyImageAdjustments(),
          ),
          Row(
            children: [
              FilterChip(
                label: const Text('قلب أفقي'),
                selected: _flipHorizontal,
                onSelected: (v) {
                  setState(() => _flipHorizontal = v);
                  _applyImageAdjustments();
                },
              ),
              const SizedBox(width: 8),
              ActionChip(
                label: const Text('إزالة الصورة'),
                onPressed: () => setState(() {
                  _selectedImageBytes = null;
                  _editedImageBytes = null;
                  _hasUnsavedChanges = false;
                }),
              ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        const Text(
          'شخصية العنكبوت',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: List.generate(
            moods.length,
            (i) => ChoiceChip(
              label: Text(moods[i]),
              selected: mood == i,
              onSelected: (_) {
                setState(() => mood = i);
                _savePrefs();
              },
            ),
          ),
        ),
        const SizedBox(height: 14),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('تشغيل الحركة في المعاينة'),
          value: animate,
          onChanged: (v) {
            setState(() => animate = v);
            _savePrefs();
          },
        ),
        const Text('سرعة الحركة'),
        Slider(
          value: speed,
          onChanged: (v) => setState(() => speed = v),
          onChangeEnd: (_) => _savePrefs(),
          activeColor: accent,
        ),
        const SizedBox(height: 10),
        const Text('ألوان التصميم', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          children: List.generate(
            colors.length,
            (i) => GestureDetector(
              onTap: () {
                setState(() => theme = i);
                _savePrefs();
              },
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: colors[i],
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: theme == i ? Colors.white : Colors.transparent,
                    width: 3,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _themes() => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'معرض القوالب',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
          ),
          const Text(
            'اختر مظهراً ليتم تطبيقه وحفظه داخل التطبيق.',
            style: TextStyle(color: Colors.white60),
          ),
          const SizedBox(height: 18),
          _themeTile(
            'Cyber Hacker',
            'أسود • أخضر • تأثيرات رقمية',
            Icons.terminal,
            [const Color(0xFF071C19), const Color(0xFF1B765C)],
            1,
          ),
          _themeTile(
            'ملعب كرة القدم',
            'عشب أخضر • أضواء • أجواء رياضية',
            Icons.sports_soccer,
            [const Color(0xFF0A4D35), const Color(0xFF70B84C)],
            2,
          ),
          _themeTile(
            'Cartoon World',
            'ألوان مرحة وشخصيات كرتونية',
            Icons.face_retouching_natural,
            [const Color(0xFF713F8C), const Color(0xFFFF9EBD)],
            3,
          ),
          _themeTile(
            'Luxury Glass',
            'زجاج • بنفسجي • إضاءة ناعمة',
            Icons.diamond,
            [const Color(0xFF30275D), const Color(0xFF8B70FF)],
            0,
          ),
          _themeTile(
            'Neon Gaming',
            'نيون وأجواء ألعاب',
            Icons.sports_esports,
            [const Color(0xFF15133D), const Color(0xFF1C8FA8)],
            4,
          ),
        ],
      );

  Widget _settings() => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'الأداء والإعدادات',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 14),
          SwitchListTile(
            title: const Text('وضع توفير الطاقة'),
            subtitle: const Text('إيقاف مؤقت الحركة لتقليل استهلاك البطارية'),
            value: powerSave,
            onChanged: (v) {
              setState(() => powerSave = v);
              _savePrefs();
            },
          ),
          ListTile(
            leading: const Icon(Icons.settings_applications),
            title: const Text('إعدادات التطبيق والصلاحيات في Android'),
            subtitle: const Text('فتح صفحة إدارة الأذونات والتطبيق الحقيقية'),
            trailing: const Icon(Icons.chevron_left),
            onTap: _openAppSettingsNative,
          ),
          ListTile(
            leading: const Icon(Icons.wifi),
            title: const Text('فحص حالة الاتصال'),
            subtitle: Text(_isOnline ? 'متصل بالإنترنت' : 'غير متصل بالإنترنت'),
            trailing: const Icon(Icons.refresh),
            onTap: _refreshConnectivity,
          ),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('حول التطبيق'),
            subtitle: Text('iStyle Studio • نسخة Android حقيقية 1.0'),
          ),
          const SizedBox(height: 16),
          const Text(
            'ملاحظة: المعاينة داخل التطبيق تخصيص داخلي للتطبيق، ولا تغيّر لانشر النظام أو خلفيات الشاشة الرئيسية تلقائياً دون صلاحيات نظام خاصة.',
            style: TextStyle(color: Colors.white54, height: 1.5),
          ),
        ],
      );

  Widget _themeTile(
    String title,
    String sub,
    IconData icon,
    List<Color> cs,
    int colorIndex,
  ) =>
      Card(
        color: const Color(0xFF1A1D30),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ListTile(
          contentPadding: const EdgeInsets.all(12),
          leading: Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(colors: cs),
            ),
            child: Icon(icon, color: Colors.white),
          ),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(
            sub,
            style: const TextStyle(fontSize: 11, color: Colors.white60),
          ),
          trailing: IconButton(
            tooltip: 'تطبيق النمط',
            icon: const Icon(Icons.check_circle_outline),
            onPressed: () {
              setState(() {
                theme = colorIndex;
                tab = 0;
              });
              _savePrefs();
              _message('تم تطبيق نمط $title.');
            },
          ),
        ),
      );

  Widget _actionCard(String title, String sub, IconData icon, VoidCallback tap) =>
      Material(
        color: const Color(0xFF1B1E31),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: tap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(icon, color: cyan, size: 25),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text(
                        sub,
                        style: const TextStyle(fontSize: 11, color: Colors.white54),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_left, color: Colors.white38),
              ],
            ),
          ),
        ),
      );

  Widget _miniIcon(IconData i, Color c, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: c.withValues(alpha: 0.2),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(i, color: c, size: 18),
        ),
      );

  Widget _pill(String t, IconData i) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.black38,
          borderRadius: BorderRadius.circular(30),
        ),
        child: Row(
          children: [
            Icon(i, size: 13),
            const SizedBox(width: 5),
            Text(t, style: const TextStyle(fontSize: 10)),
          ],
        ),
      );

  void _message(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }
}

class SpiderPreview extends StatefulWidget {
  final int mood;
  final bool animate;
  final double speed;

  const SpiderPreview({
    super.key,
    required this.mood,
    required this.animate,
    required this.speed,
  });

  @override
  State<SpiderPreview> createState() => _SpiderPreviewState();
}

class _SpiderPreviewState extends State<SpiderPreview>
    with SingleTickerProviderStateMixin {
  late final AnimationController c;

  Duration get _duration =>
      Duration(milliseconds: (5200 - widget.speed * 4200).round());

  @override
  void initState() {
    super.initState();
    c = AnimationController(vsync: this, duration: _duration);
    if (widget.animate) c.repeat();
  }

  @override
  void didUpdateWidget(covariant SpiderPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.speed != widget.speed) c.duration = _duration;
    if (widget.animate && (!oldWidget.animate || oldWidget.speed != widget.speed)) {
      c.repeat();
    } else if (!widget.animate && oldWidget.animate) {
      c.stop();
      c.value = 0;
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: c,
        builder: (context, _) => CustomPaint(
          painter: SpiderPainter(
            phase: widget.animate ? c.value : 0,
            mood: widget.mood,
          ),
          child: const SizedBox.expand(),
        ),
      );
}

class SpiderPainter extends CustomPainter {
  final double phase;
  final int mood;

  SpiderPainter({required this.phase, required this.mood});

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF15131C);
    final fill = Paint()..color = const Color(0xFF252331);
    final cx = s.width / 2 + math.sin(phase * math.pi * 2) * 22;
    final cy = s.height / 2 + math.sin(phase * math.pi * 4) * 5;

    for (int side in [-1, 1]) {
      for (int i = 0; i < 4; i++) {
        final y = cy - 18 + i * 12;
        final bend = math.sin(phase * math.pi * 2 + i + side) * 5;
        final path = Path()
          ..moveTo(cx + side * 8, y)
          ..quadraticBezierTo(
            cx + side * (23 + bend),
            y - 12,
            cx + side * (34 + bend),
            y + ((i % 2 == 0) ? -13 : 13),
          );
        canvas.drawPath(path, p);
      }
    }

    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, cy + 10), width: 29, height: 38),
      fill,
    );
    canvas.drawCircle(Offset(cx, cy - 13), 17, fill);

    final eye = Paint()
      ..color = mood == 1 || mood == 2 ? Colors.redAccent : Colors.white;
    canvas.drawCircle(Offset(cx - 6, cy - 16), 3.5, eye);
    canvas.drawCircle(Offset(cx + 6, cy - 16), 3.5, eye);

    final shine = Paint()..color = Colors.white.withValues(alpha: 0.35);
    canvas.drawCircle(Offset(cx - 9, cy - 22), 2, shine);

    if (mood == 4) {
      final arc = Paint()
        ..color = const Color(0xFFFFD166)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawArc(
        Rect.fromCenter(center: Offset(cx, cy + 34), width: 35, height: 12),
        0,
        math.pi,
        false,
        arc,
      );
    }

    if (mood == 1 || mood == 2) {
      final brow = Paint()
        ..color = Colors.redAccent
        ..strokeWidth = 2;
      canvas.drawLine(
        Offset(cx - 12, cy - 25),
        Offset(cx - 3, cy - 22),
        brow,
      );
      canvas.drawLine(
        Offset(cx + 12, cy - 25),
        Offset(cx + 3, cy - 22),
        brow,
      );
    }
  }

  @override
  bool shouldRepaint(covariant SpiderPainter old) =>
      old.phase != phase || old.mood != mood;
}