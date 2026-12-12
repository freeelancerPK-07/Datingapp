import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:version1/models/user_profile_model.dart';
import 'package:version1/screens/home_screen.dart';
import 'package:version1/services/api_service.dart';
import 'package:version1/services/app_state.dart';
import 'package:version1/widgets/app_image.dart';

/// 5-Step Streamlined Profile Setup Onboarding Screen
class ProfileSetupScreen extends StatefulWidget {
  final bool isEditing;
  const ProfileSetupScreen({super.key, this.isEditing = false});

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  static const int _kTotalSteps = 5;

  late PageController _pageController;
  int _currentStep = 1; // 1 to 5 (PageView index 0 to 4)

  // Profile Form State
  late TextEditingController _nameController;
  DateTime? _selectedDob;
  String _selectedGender = '';
  String _selectedPhotoUrl = '';
  final List<String> _selectedLanguages = [];

  bool _isUploadingPhoto = false;
  bool _isSavingFinalProfile = false;

  // Available Languages
  final List<String> _kAllLanguages = const [
    'Tamil',
    'English',
    'Hindi',
    'Telugu',
    'Kannada',
    'Malayalam',
    'Bengali',
    'Marathi',
    'Other',
  ];

  @override
  void initState() {
    super.initState();
    if (AppState.instance.backendUserId == null) {
      const storage = FlutterSecureStorage(
        aOptions: AndroidOptions(
          resetOnError: true,
        ),
      );
      storage.read(key: 'user_id').then((uid) {
        if (uid != null && uid.isNotEmpty) {
          AppState.instance.setBackendUserId(uid);
        }
      });
      storage.read(key: 'user_token').then((tok) {
        if (tok != null && tok.isNotEmpty) {
          ApiService.instance.setAuthToken(tok);
        }
      });
    }
    final initialProfile = AppState.instance.userProfile;
    _currentStep = initialProfile.currentStep.clamp(1, _kTotalSteps);
    _pageController = PageController(initialPage: _currentStep - 1);

    _nameController = TextEditingController(text: initialProfile.name);
    _selectedDob = initialProfile.dob ?? DateTime(2003, 8, 15);
    _selectedGender = initialProfile.gender.isNotEmpty ? initialProfile.gender : 'Male';
    _selectedPhotoUrl = initialProfile.photoUrl.isNotEmpty
        ? initialProfile.photoUrl
        : initialProfile.galleryPhotos.firstWhere(
            (p) => p.trim().isNotEmpty,
            orElse: () => '',
          );

    if (initialProfile.languages.isNotEmpty) {
      _selectedLanguages.addAll(initialProfile.languages);
    } else {
      _selectedLanguages.addAll(['Tamil', 'English', 'Hindi']);
    }

    _nameController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _pageController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Validation Helpers
  // ---------------------------------------------------------------------------
  int get _calculatedAge {
    if (_selectedDob == null) return 0;
    final now = DateTime.now();
    int age = now.year - _selectedDob!.year;
    if (now.month < _selectedDob!.month ||
        (now.month == _selectedDob!.month && now.day < _selectedDob!.day)) {
      age--;
    }
    return age;
  }

  bool get _isAdult => _calculatedAge >= 18;

  bool get _isCurrentStepValid {
    switch (_currentStep) {
      case 1:
        final trimmed = _nameController.text.trim();
        return trimmed.length >= 2 &&
            trimmed.length <= 30 &&
            RegExp(r"^[a-zA-Z\s.'-]+$").hasMatch(trimmed);
      case 2:
        return _selectedDob != null && _isAdult;
      case 3:
        return _selectedGender.isNotEmpty;
      case 4:
        return _selectedPhotoUrl.trim().isNotEmpty && !_isUploadingPhoto;
      case 5:
        return _selectedLanguages.isNotEmpty;
      default:
        return false;
    }
  }

  UserProfile _buildProfile({
    required String mainPhoto,
    required bool profileCompleted,
    required int currentStep,
  }) {
    final existing = AppState.instance.userProfile;
    final resolvedPhoto = mainPhoto.trim();
    return UserProfile(
      name: _nameController.text.trim(),
      dob: _selectedDob,
      explicitAge: existing.explicitAge ?? (_calculatedAge >= 18 ? _calculatedAge : null),
      gender: _selectedGender,
      photoUrl: resolvedPhoto,
      galleryPhotos: resolvedPhoto.isNotEmpty ? [resolvedPhoto] : const [],
      bio: existing.bio,
      work: existing.work,
      job: existing.job,
      lookingFor: existing.lookingFor,
      prompts: existing.prompts,
      interests: existing.interests,
      languages: _selectedLanguages,
      city: existing.city,
      state: existing.state,
      country: existing.country,
      notificationsEnabled: existing.notificationsEnabled,
      cameraEnabled: existing.cameraEnabled,
      microphoneEnabled: existing.microphoneEnabled,
      profileCompleted: profileCompleted,
      currentStep: currentStep,
    );
  }

  // Save draft state to AppState
  void _saveDraft() {
    AppState.instance.saveOnboardingDraft(
      _buildProfile(
        mainPhoto: _selectedPhotoUrl,
        profileCompleted: false,
        currentStep: _currentStep,
      ),
    );
  }

  void _goToNextStep() {
    HapticFeedback.lightImpact();
    FocusScope.of(context).unfocus();

    if (_currentStep < _kTotalSteps) {
      setState(() {
        _currentStep++;
      });
      _pageController.animateToPage(
        _currentStep - 1,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeInOutCubic,
      );
      _saveDraft();
    } else {
      _handleFinalSubmission();
    }
  }

  void _goToPreviousStep() {
    HapticFeedback.lightImpact();
    FocusScope.of(context).unfocus();

    if (_currentStep > 1) {
      setState(() {
        _currentStep--;
      });
      _pageController.animateToPage(
        _currentStep - 1,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeInOutCubic,
      );
      _saveDraft();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _handleFinalSubmission() async {
    if (_isSavingFinalProfile) return;
    setState(() => _isSavingFinalProfile = true);
    HapticFeedback.heavyImpact();

    if (AppState.instance.backendUserId == null) {
      try {
        const storage = FlutterSecureStorage(
          aOptions: AndroidOptions(
            resetOnError: true,
          ),
        );
        final uid = await storage.read(key: 'user_id');
        if (uid != null && uid.isNotEmpty) {
          AppState.instance.setBackendUserId(uid);
        }
        final token = await storage.read(key: 'user_token');
        if (token != null && token.isNotEmpty) {
          ApiService.instance.setAuthToken(token);
        }
      } catch (_) {}
    }

    String mainPhoto = _selectedPhotoUrl.trim();
    if (mainPhoto.isNotEmpty && !mainPhoto.startsWith('http')) {
      final uploaded = await ApiService.instance.uploadImage(mainPhoto);
      if (uploaded != null && uploaded.isNotEmpty) {
        mainPhoto = uploaded;
      }
    }

    final finalProfile = _buildProfile(
      mainPhoto: mainPhoto,
      profileCompleted: true,
      currentStep: _kTotalSteps,
    );

    await AppState.instance.completeProfileSetup(finalProfile);

    if (!mounted) return;
    setState(() => _isSavingFinalProfile = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Row(
          children: [
            Icon(Icons.check_circle_rounded, color: Colors.white),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Profile completed successfully! Welcome to LinkUp.',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF007A78),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const HomeScreen()),
      (route) => false,
    );
  }

  // ---------------------------------------------------------------------------
  // Build Methods
  // ---------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            // Top App Bar with Back Arrow & Progress Bar
            _buildTopProgressHeader(),

            // Main 5-step PageView
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  _buildStep1Name(),
                  _buildStep2Birthday(),
                  _buildStep3Gender(),
                  _buildStep4ProfilePhoto(),
                  _buildStep7Languages(),
                ],
              ),
            ),

            // Bottom CTA Container
            _buildBottomBar(),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Top Header with Progress Bar
  // ---------------------------------------------------------------------------
  Widget _buildTopProgressHeader() {
    final progress = _currentStep / _kTotalSteps;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 16, 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFFE5F7F4),
            Colors.white,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  color: Color(0xFF0F2B32),
                  size: 24,
                ),
                onPressed: _goToPreviousStep,
              ),
              Expanded(
                child: Text(
                  'Step $_currentStep of $_kTotalSteps',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF007A78),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              backgroundColor: const Color(0xFFCEF1EB),
              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF007A78)),
            ),
          ),
        ],
      ),
    );
  }

  // Common Header Section for Each Screen
  Widget _buildScreenHeader({required String title, required String subtitle}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: GoogleFonts.playfairDisplay(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF0F2B32),
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            color: const Color(0xFF6B7280),
            fontWeight: FontWeight.w500,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // STEP 1: Name
  // ---------------------------------------------------------------------------
  Widget _buildStep1Name() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          _buildScreenHeader(
            title: "What's your name?",
            subtitle: "Let's start with your name.",
          ),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: _nameController.text.trim().length >= 2
                    ? const Color(0xFF007A78)
                    : const Color(0xFFE5E7EB),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                const Icon(
                  Icons.person_outline_rounded,
                  color: Color(0xFF007A78),
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _nameController,
                    autofocus: true,
                    textCapitalization: TextCapitalization.words,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0F2B32),
                    ),
                    decoration: InputDecoration(
                      hintText: 'Enter your first name',
                      hintStyle: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        color: const Color(0xFF9CA3AF),
                        fontWeight: FontWeight.w500,
                      ),
                      border: InputBorder.none,
                    ),
                  ),
                ),
                if (_nameController.text.trim().length >= 2)
                  const Icon(Icons.check_circle_rounded, color: Color(0xFF007A78), size: 20),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'This is how it will appear on your LinkUp profile.',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              color: const Color(0xFF9CA3AF),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // STEP 2: Birthday
  // ---------------------------------------------------------------------------
  Widget _buildStep2Birthday() {
    final age = _calculatedAge;
    final isTooYoung = _selectedDob != null && age < 18;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          _buildScreenHeader(
            title: "When's your birthday?",
            subtitle: "You must be at least 18 years old\nto use LinkUp.",
          ),
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: _pickBirthdayDate,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: isTooYoung
                      ? const Color(0xFFEF4444)
                      : (_selectedDob != null ? const Color(0xFF007A78) : const Color(0xFFE5E7EB)),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.calendar_today_outlined,
                    color: Color(0xFF007A78),
                    size: 22,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      _selectedDob != null
                          ? '${_formatDate(_selectedDob!)} ($age years old)'
                          : 'Select date of birth',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: _selectedDob != null
                            ? (isTooYoung ? const Color(0xFFEF4444) : const Color(0xFF0F2B32))
                            : const Color(0xFF9CA3AF),
                      ),
                    ),
                  ),
                  const Icon(Icons.arrow_drop_down_rounded, color: Color(0xFF007A78)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (isTooYoung)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFCA5A5)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'You must be at least 18 years old to join LinkUp.',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFFDC2626),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Text(
              'Your age will be calculated automatically',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                color: const Color(0xFF9CA3AF),
              ),
            ),
        ],
      ),
    );
  }

  void _pickBirthdayDate() async {
    final now = DateTime.now();

    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDob ?? DateTime(now.year - 21, 8, 15),
      firstDate: DateTime(1940),
      lastDate: now,
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFF007A78),
              onPrimary: Colors.white,
              onSurface: Color(0xFF0F2B32),
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        _selectedDob = picked;
      });
      _saveDraft();
    }
  }

  String _formatDate(DateTime dt) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
  }

  // ---------------------------------------------------------------------------
  // STEP 3: Gender
  // ---------------------------------------------------------------------------
  Widget _buildStep3Gender() {
    final genders = [
      {'label': 'Male', 'icon': Icons.male_rounded, 'color': const Color(0xFF0284C7)},
      {'label': 'Female', 'icon': Icons.female_rounded, 'color': const Color(0xFFEC4899)},
      {'label': 'Other', 'icon': Icons.person_outline_rounded, 'color': const Color(0xFF10B981)},
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          _buildScreenHeader(
            title: "What's your gender?",
            subtitle: "This helps us show you better\nsuggestions.",
          ),
          ...genders.map((g) {
            final isSelected = _selectedGender == g['label'];
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _selectedGender = g['label'] as String);
                  _saveDraft();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  decoration: BoxDecoration(
                    color: isSelected ? const Color(0xFFF0FAF8) : Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: isSelected ? const Color(0xFF007A78) : const Color(0xFFE5E7EB),
                      width: isSelected ? 2.0 : 1.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.03),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Icon(
                        g['icon'] as IconData,
                        color: g['color'] as Color,
                        size: 26,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          g['label'] as String,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF0F2B32),
                          ),
                        ),
                      ),
                      Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isSelected ? const Color(0xFF007A78) : const Color(0xFFD1D5DB),
                            width: 2,
                          ),
                          color: isSelected ? const Color(0xFF007A78) : Colors.transparent,
                        ),
                        child: isSelected
                            ? Center(
                                child: Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.white,
                                  ),
                                ),
                              )
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // STEP 4: Profile Photo (Single Photo)
  // ---------------------------------------------------------------------------
  Widget _buildStep4ProfilePhoto() {
    final hasPhoto = _selectedPhotoUrl.trim().isNotEmpty;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          _buildScreenHeader(
            title: 'Add a profile photo',
            subtitle: 'Choose one clear photo so people\nrecognize you instantly.',
          ),
          const SizedBox(height: 8),

          // Single large rounded photo preview
          GestureDetector(
            onTap: _isUploadingPhoto ? null : () => _pickRealPhoto(isCamera: false),
            child: Container(
              width: 220,
              height: 270,
              decoration: BoxDecoration(
                color: const Color(0xFFF3F4F6),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: hasPhoto ? const Color(0xFF007A78) : const Color(0xFFD1D5DB),
                  width: hasPhoto ? 2.5 : 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasPhoto)
                    AppImage(
                      path: _selectedPhotoUrl,
                      fit: BoxFit.cover,
                      borderRadius: BorderRadius.circular(22),
                    )
                  else
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: const BoxDecoration(
                            color: Color(0xFFE5F7F4),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.add_a_photo_outlined,
                            size: 36,
                            color: Color(0xFF007A78),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Tap to upload photo',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF007A78),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'JPG or PNG',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            color: const Color(0xFF9CA3AF),
                          ),
                        ),
                      ],
                    ),
                  if (hasPhoto && !_isUploadingPhoto)
                    Positioned(
                      top: 10,
                      right: 10,
                      child: GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedPhotoUrl = '');
                          _saveDraft();
                        },
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: const BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.close_rounded, size: 18, color: Colors.white),
                        ),
                      ),
                    ),
                  if (_isUploadingPhoto)
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.black45,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: const Center(
                        child: SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2.5,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 22),

          // Action Buttons: Camera & Gallery
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildPhotoPickerButton(
                icon: Icons.camera_alt_outlined,
                label: hasPhoto ? 'Retake' : 'Camera',
                onTap: _isUploadingPhoto ? null : () => _pickRealPhoto(isCamera: true),
              ),
              const SizedBox(width: 14),
              _buildPhotoPickerButton(
                icon: Icons.photo_library_outlined,
                label: hasPhoto ? 'Change' : 'Gallery',
                onTap: _isUploadingPhoto ? null : () => _pickRealPhoto(isCamera: false),
              ),
            ],
          ),

          if (hasPhoto) ...[
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: _isUploadingPhoto
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedPhotoUrl = '');
                      _saveDraft();
                    },
              icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFEF4444)),
              label: Text(
                'Remove photo',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFFEF4444),
                ),
              ),
            ),
          ],

          const SizedBox(height: 20),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF9FAFB),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Row(
              children: [
                const Icon(Icons.verified_rounded, color: Color(0xFF007A78), size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Real photos help build trust and get 3x more connections on LinkUp.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF4B5563),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotoPickerButton({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFF0FAF8),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFCEF1EB)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: const Color(0xFF007A78), size: 20),
            const SizedBox(width: 8),
            Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF007A78),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _pickRealPhoto({required bool isCamera}) async {
    HapticFeedback.selectionClick();
    setState(() => _isUploadingPhoto = true);

    final pickedPath = isCamera
        ? await AppImagePickerService.pickFromCamera()
        : await AppImagePickerService.pickFromGallery();

    if (!mounted) return;

    if (pickedPath != null) {
      String finalPath = pickedPath;
      if (!pickedPath.startsWith('http')) {
        final uploaded = await ApiService.instance.uploadImage(pickedPath);
        if (!mounted) return;
        if (uploaded != null && uploaded.isNotEmpty) {
          finalPath = uploaded;
        }
      }
      setState(() {
        _isUploadingPhoto = false;
        _selectedPhotoUrl = finalPath;
      });
      _saveDraft();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isCamera ? 'Photo captured with Camera.' : 'Photo selected from Gallery.',
            style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
          ),
          duration: const Duration(seconds: 1),
          backgroundColor: const Color(0xFF007A78),
        ),
      );
    } else {
      setState(() => _isUploadingPhoto = false);
    }
  }

  // ---------------------------------------------------------------------------
  // STEP 5: Languages (Final Step)
  // ---------------------------------------------------------------------------
  Widget _buildStep7Languages() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          _buildScreenHeader(
            title: "Which languages\ndo you know?",
            subtitle: "Select the languages you're comfortable\nwith.",
          ),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: _kAllLanguages.map((lang) {
              final isSelected = _selectedLanguages.contains(lang);

              return InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    if (isSelected) {
                      _selectedLanguages.remove(lang);
                    } else {
                      _selectedLanguages.add(lang);
                    }
                  });
                  _saveDraft();
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  decoration: BoxDecoration(
                    color: isSelected ? const Color(0xFF007A78) : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isSelected ? const Color(0xFF007A78) : const Color(0xFFE5E7EB),
                      width: 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: isSelected
                            ? const Color(0xFF007A78).withValues(alpha: 0.2)
                            : Colors.black.withValues(alpha: 0.02),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isSelected) ...[
                        const Icon(Icons.check_rounded, color: Colors.white, size: 16),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        lang,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                          color: isSelected ? Colors.white : const Color(0xFF1E293B),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Bottom Bar with Continue / Finish & Explore Button
  // ---------------------------------------------------------------------------
  Widget _buildBottomBar() {
    final isValid = _isCurrentStepValid;
    final isFinalStep = _currentStep == _kTotalSteps;

    String buttonLabel;
    if (_currentStep == 4 && _isUploadingPhoto) {
      buttonLabel = 'Uploading photo...';
    } else if (_currentStep == 4 && _selectedPhotoUrl.trim().isEmpty) {
      buttonLabel = 'Add a profile photo';
    } else if (isFinalStep) {
      buttonLabel = 'Finish & Explore';
    } else {
      buttonLabel = 'Continue';
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFF3F4F6), width: 1)),
      ),
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: isValid
                ? const LinearGradient(
                    colors: [Color(0xFF007A78), Color(0xFF005F5D)],
                  )
                : null,
            color: isValid ? null : const Color(0xFFE5E7EB),
            borderRadius: BorderRadius.circular(18),
            boxShadow: isValid
                ? [
                    BoxShadow(
                      color: const Color(0xFF007A78).withValues(alpha: 0.3),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: ElevatedButton(
            onPressed: isValid && !_isSavingFinalProfile ? _goToNextStep : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.transparent,
              shadowColor: Colors.transparent,
              disabledBackgroundColor: Colors.transparent,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            ),
            child: _isSavingFinalProfile
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2.5,
                    ),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        buttonLabel,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: isValid ? Colors.white : const Color(0xFF9CA3AF),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.arrow_forward_rounded,
                        color: isValid ? Colors.white : const Color(0xFF9CA3AF),
                        size: 18,
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
