import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:version1/constants/app_icon_base64.dart';
import 'package:version1/constants/svg_assets.dart';
import 'package:version1/models/creator_model.dart';
import 'package:version1/screens/become_creator_screen.dart';
import 'package:version1/screens/creator_detail_screen.dart';
import 'package:version1/screens/creator_profile_sheet.dart';
import 'package:version1/screens/liked_saved_screen.dart';
import 'package:version1/screens/profile_self_screen.dart';
import 'package:version1/screens/recharge_packages_sheet.dart';
import 'package:version1/screens/video_calls_screen.dart';
import 'package:version1/screens/creator_studio_screen.dart';
import 'package:version1/screens/wallet_screen.dart';
import 'package:version1/services/app_state.dart';
import 'package:version1/widgets/app_image.dart';
import 'package:version1/widgets/coin_icon.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentTabIndex = 0;
  final TextEditingController _searchController = TextEditingController();

  String _selectedCountry = 'All Countries';
  String _selectedCategory = 'Featured';
  final List<String> _selectedLanguages = [];
  String _selectedGender = 'All';
  RangeValues _ageRange = const RangeValues(18, 50);
  bool _verifiedOnly = false;
  bool _onlineOnly = false;
  bool _showCallPermissionBanner = false;
  bool _needsNotificationPermission = false;
  bool _needsFullScreenIntentPermission = false;
  bool _permissionBannerDismissed = false;










  static const List<String> _categories = [
    'Featured',
    'Top Rated',
    'Trending',
    'Recommended',
    'Live Now',
  ];

  static const List<String> _availableLanguages = [
    'Tamil',
    'English',
    'Hindi',
    'Telugu',
    'Malayalam',
    'Kannada',
  ];


  Map<String, dynamic> _buildCreatorMap(CreatorModel c) {
    final photo = CreatorModel.sanitizeImageUrl(c.photoUrl);
    final gallery = c.galleryPhotos
        .map((p) => CreatorModel.sanitizeImageUrl(p))
        .where((p) => p.isNotEmpty)
        .toList();
    final firstImage = photo.isNotEmpty
        ? photo
        : (gallery.isNotEmpty
            ? gallery.first
            : '');

    final List<String> allImages = [];
    if (firstImage.isNotEmpty) allImages.add(firstImage);
    for (final img in gallery) {
      if (!allImages.contains(img)) allImages.add(img);
    }

    return {
      'id': c.id,
      'userId': c.userId,
      'name': c.name,
      'age': c.age,
      'profession': c.profession,
      'location': c.location,
      'country': 'India',
      'distance': '',
      'diamondsPerMin': c.diamondsPerMin,
      'photoUrl': firstImage,
      'image': firstImage,
      'galleryPhotos': allImages,
      'avatar': firstImage,
      'caption': c.bio,
      'bio': c.bio,
      'followers': AppState.instance.getCreatorFollowerCount(c.id, initialCount: int.tryParse(c.followers) ?? 0).toString(),
      'rating': (c.reviewCount > 0 && c.rating > 0) ? c.rating.toStringAsFixed(1) : 'New',
      'reviewCount': c.reviewCount,
      'likes': AppState.instance.getCreatorLikeCount(c.id, initialCount: c.likesCount),
      'comments': c.reviewCount,
      'tags': c.tags,
      'categories': ['Featured', 'Trending', 'Recommended'],
      'languages': c.languages,
      'gender': c.gender,
      'isVerified': c.isVerified,
      'isOnline': c.isOnline,
      'isBusy': c.isBusy,
      'isLiked': AppState.instance.isCreatorLiked(c.id),
      'isFollowing': AppState.instance.isCreatorFollowed(c.id),
      'isSaved': AppState.instance.isCreatorSaved(c.id),
      'tier': c.tier,
      'videoCallPrice': c.videoCallPrice,
      'voiceCallPrice': c.voiceCallPrice,
      'photoPrice': c.photoPrice,
      'effectiveRatePerMin': c.effectiveRatePerMin,
      'originalRatePerMin': c.originalRatePerMin,
      'isHappyHour': c.isHappyHour,
      'happyHourEndsAt': c.happyHourEndsAt?.toIso8601String(),
      'isBoosted': c.isBoosted,
      'boostUntil': c.boostUntil?.toIso8601String(),
    };
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppState.instance.syncCreatorsFromBackend();
      }
    });
    _checkCallPermissionsOnce();
  }

  Future<void> _checkCallPermissionsOnce() async {
    if (kIsWeb) return;
    try {
      final notifStatus = await Permission.notification.status;
      final needsNotif = !notifStatus.isGranted && !notifStatus.isProvisional;

      bool needsFullScreen = false;
      if (defaultTargetPlatform == TargetPlatform.android) {
        try {
          final canFullScreen = await FlutterCallkitIncoming.canUseFullScreenIntent();
          if (canFullScreen == false) {
            needsFullScreen = true;
          }
        } catch (_) {
          // Skip safely on unsupported platforms or tests.
        }
      }

      if (!mounted) return;
      setState(() {
        _needsNotificationPermission = needsNotif;
        _needsFullScreenIntentPermission = needsFullScreen;
        _showCallPermissionBanner =
            (needsNotif || needsFullScreen) && !_permissionBannerDismissed;
      });
    } catch (_) {
      // Skip safely on web or widget tests where platform channels are unavailable.
    }
  }

  Future<void> _enableCallPermissions() async {
    if (kIsWeb) return;
    try {
      if (_needsNotificationPermission) {
        final status = await Permission.notification.request();
        if (status.isPermanentlyDenied) {
          await openAppSettings();
        }
      }
      if (_needsFullScreenIntentPermission &&
          defaultTargetPlatform == TargetPlatform.android) {
        try {
          await FlutterCallkitIncoming.requestFullIntentPermission();
        } catch (_) {}
      }
    } catch (_) {}
    await _checkCallPermissionsOnce();
  }

  Widget _buildCallPermissionBanner() {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDFA),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: LinkUpTheme.primaryTeal.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: LinkUpTheme.primaryTeal.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.notifications_active_outlined,
              color: LinkUpTheme.primaryTeal,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Allow call alerts',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: LinkUpTheme.darkSlate,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Enable notifications & full-screen ring so you never miss a call.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    color: const Color(0xFF4B5563),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: _enableCallPermissions,
            style: TextButton.styleFrom(
              backgroundColor: LinkUpTheme.primaryTeal,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'Enable',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            icon: const Icon(Icons.close, size: 18, color: Color(0xFF6B7280)),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            tooltip: 'Dismiss',
            onPressed: () {
              setState(() {
                _permissionBannerDismissed = true;
                _showCallPermissionBanner = false;
              });
            },
          ),
        ],
      ),
    );
  }


  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  int get _activeFiltersCount {
    int count = 0;
    if (_selectedCountry != 'All Countries') count++;
    if (_selectedCategory != 'Featured') count++;
    if (_selectedLanguages.isNotEmpty) count += _selectedLanguages.length;
    if (_selectedGender != 'All') count++;
    if (_ageRange.start > 18 || _ageRange.end < 50) count++;
    if (_verifiedOnly) count++;
    if (_onlineOnly) count++;
    if (_searchController.text.trim().isNotEmpty) count++;
    return count;
  }

  List<Map<String, dynamic>> get _filteredCreators {
    final query = _searchController.text.trim().toLowerCase();
    final liveModels = AppState.instance.discoveryCreators;
    final sourceList = liveModels.map(_buildCreatorMap).toList();
    final filtered = sourceList.where((creator) {
      // 1. Search Query Filter
      if (query.isNotEmpty) {
        final name = (creator['name'] as String? ?? '').toLowerCase();
        final profession = (creator['profession'] as String? ?? '').toLowerCase();
        final bio = (creator['bio'] as String? ?? '').toLowerCase();
        final location = (creator['location'] as String? ?? '').toLowerCase();
        final tags = ((creator['tags'] as List<dynamic>?) ?? [])
            .map((e) => e.toString().toLowerCase())
            .toList();
        final languages = ((creator['languages'] as List<dynamic>?) ?? [])
            .map((e) => e.toString().toLowerCase())
            .toList();

        final matchesName = name.contains(query);
        final matchesProfession = profession.contains(query);
        final matchesBio = bio.contains(query);
        final matchesLocation = location.contains(query);
        final matchesTags = tags.any((t) => t.contains(query));
        final matchesLangs = languages.any((l) => l.contains(query));

        if (!matchesName &&
            !matchesProfession &&
            !matchesBio &&
            !matchesLocation &&
            !matchesTags &&
            !matchesLangs) {
          return false;
        }
      }

      // 2. Country Filter
      if (_selectedCountry != 'All Countries') {
        final country = creator['country'] as String? ?? 'India';
        if (country.toLowerCase() != _selectedCountry.toLowerCase()) {
          return false;
        }
      }

      // 3. Category Filter
      if (_selectedCategory != 'Featured') {
        if (_selectedCategory == 'Live Now') {
          if ((creator['isOnline'] as bool? ?? false) != true) return false;
        } else if (_selectedCategory == 'Top Rated') {
          final rating = double.tryParse(creator['rating']?.toString() ?? '0') ?? 0;
          if (rating < 4.9) return false;
        } else {
          final categories = ((creator['categories'] as List<dynamic>?) ?? [])
              .map((c) => c.toString())
              .toList();
          if (!categories.contains(_selectedCategory)) return false;
        }
      }

      // 4. Gender Filter
      if (_selectedGender != 'All') {
        final gender = creator['gender'] as String? ?? '';
        if (gender.toLowerCase() != _selectedGender.toLowerCase()) return false;
      }

      // 5. Age Range
      final age = (creator['age'] as num?)?.toInt() ?? 20;
      if (age < _ageRange.start || age > _ageRange.end) return false;

      // 6. Verified Only
      if (_verifiedOnly && (creator['isVerified'] as bool? ?? false) != true) {
        return false;
      }

      // 7. Online Only
      if (_onlineOnly && (creator['isOnline'] as bool? ?? false) != true) {
        return false;
      }

      // 8. Language Filter
      if (_selectedLanguages.isNotEmpty) {
        final langs = ((creator['languages'] as List<dynamic>?) ?? [])
            .map((l) => l.toString())
            .toList();
        final hasAnyLang = _selectedLanguages.any((l) => langs.contains(l));
        if (!hasAnyLang) return false;
      }

      return true;
    }).toList();

    // Prioritize Online & Available creators first so users can call immediately
    int availabilityRank(Map<String, dynamic> c) {
      final isOnline = c['isOnline'] == true;
      final isBusy = c['isBusy'] == true;
      if (isOnline && !isBusy) return 0;
      if (isOnline && isBusy) return 1;
      return 2;
    }

    filtered.sort((a, b) => availabilityRank(a).compareTo(availabilityRank(b)));
    return filtered;
  }

  CreatorModel _convertToCreatorModel(Map<String, dynamic> c) {
    final isOnline = c['isOnline'] == true;
    final isBusy = c['isBusy'] == true;
    final reviewCount = (c['reviewCount'] as num?)?.toInt() ?? 0;
    final rating = reviewCount > 0 ? (double.tryParse(c['rating']?.toString() ?? '') ?? 0.0) : 0.0;
    final langs = ((c['languages'] as List<dynamic>?) ?? ['Tamil', 'English', 'Hindi'])
        .map((e) => e.toString())
        .toList();
    final photo = CreatorModel.sanitizeImageUrl((c['photoUrl'] as String?) ?? (c['image'] as String?) ?? (c['avatar'] as String?) ?? '');
    final rawGallery = (c['galleryPhotos'] as List<dynamic>?)
            ?.map((e) => CreatorModel.sanitizeImageUrl(e.toString()))
            .where((e) => e.isNotEmpty)
            .toList() ??
        [];
    final List<String> finalGallery = [];
    if (photo.isNotEmpty) finalGallery.add(photo);
    for (final g in rawGallery) {
      if (!finalGallery.contains(g)) finalGallery.add(g);
    }

    return CreatorModel(
      id: c['id']?.toString() ?? 'c1',
      userId: c['userId']?.toString(),
      name: c['name'] ?? 'Creator',
      age: (c['age'] as num?)?.toInt() ?? 22,
      photoUrl: photo,
      galleryPhotos: finalGallery,
      isOnline: isOnline,
      isBusy: isBusy,
      gender: c['gender']?.toString() ?? 'Female',
      isVerified: c['isVerified'] == true,
      isActive: true,
      bio: c['bio'] ?? c['caption'] ?? '',
      diamondsPerMin: (c['diamondsPerMin'] as num?)?.toInt() ?? 50,
      location: c['location'] ?? 'India',
      tags: ((c['tags'] as List<dynamic>?) ?? ['Creator']).map((e) => e.toString()).toList(),
      languages: langs,
      rating: rating,
      reviewCount: reviewCount,
      likesCount: (c['likes'] as num?)?.toInt() ?? (c['likesCount'] as num?)?.toInt() ?? 0,
      statusText: !isOnline ? 'Offline' : (isBusy ? 'Busy' : 'Online'),
      profession: c['profession'] ?? 'Fashion Designer',
      followers: AppState.instance.getCreatorFollowerCount(c['id']?.toString() ?? '', initialCount: int.tryParse(c['followers']?.toString() ?? '0') ?? 0).toString(),
      responseTime: c['responseTime'] ?? 'Under 5m',
      tier: c['tier'] ?? 'VIP',
      videoCallPrice: (c['videoCallPrice'] as num?)?.toInt() ?? (c['diamondsPerMin'] as num?)?.toInt() ?? 50,
      voiceCallPrice: (c['voiceCallPrice'] as num?)?.toInt() ?? 300,
      photoPrice: (c['photoPrice'] as num?)?.toInt() ?? 200,
      effectiveRatePerMin: (c['effectiveRatePerMin'] as num?)?.toInt() ??
          (c['videoCallPrice'] as num?)?.toInt() ??
          (c['diamondsPerMin'] as num?)?.toInt() ??
          50,
      originalRatePerMin: (c['originalRatePerMin'] as num?)?.toInt() ??
          (c['videoCallPrice'] as num?)?.toInt() ??
          (c['diamondsPerMin'] as num?)?.toInt() ??
          50,
      isHappyHour: c['isHappyHour'] == true,
      happyHourEndsAt: c['happyHourEndsAt'] != null ? DateTime.tryParse(c['happyHourEndsAt'].toString()) : null,
      isBoosted: c['isBoosted'] == true,
      boostUntil: c['boostUntil'] != null ? DateTime.tryParse(c['boostUntil'].toString()) : null,
    );
  }

  void _openCreatorProfile(Map<String, dynamic> c) async {
    HapticFeedback.lightImpact();
    final creatorModel = _convertToCreatorModel(c);
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CreatorDetailScreen(creator: creatorModel),
      ),
    );
    if (mounted) {
      setState(() {
        final id = c['id']?.toString() ?? '';
        c['isLiked'] = AppState.instance.isCreatorLiked(id);
        c['likes'] = AppState.instance.getCreatorLikeCount(id, initialCount: 0);
        c['isFollowing'] = AppState.instance.isCreatorFollowed(id);
        c['followers'] = AppState.instance.getCreatorFollowerCount(id, initialCount: 0).toString();
      });
    }
  }
  void _showAdvancedFiltersSheet() {
    List<String> tempLanguages = List.from(_selectedLanguages);
    String tempGender = _selectedGender;
    RangeValues tempAgeRange = _ageRange;
    bool tempVerifiedOnly = _verifiedOnly;
    bool tempOnlineOnly = _onlineOnly;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Container(
              height: MediaQuery.of(context).size.height * 0.85,
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
              ),
              child: Column(
                children: [
                  Container(
                    width: 44,
                    height: 4,
                    margin: const EdgeInsets.only(top: 12, bottom: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE5E7EB),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Filter Creators',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF111111),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            setSheetState(() {
                              tempLanguages.clear();
                              tempGender = 'All';
                              tempAgeRange = const RangeValues(18, 50);
                              tempVerifiedOnly = false;
                              tempOnlineOnly = false;
                            });
                          },
                          child: Text(
                            'Reset All',
                            style: GoogleFonts.plusJakartaSans(
                              color: const Color(0xFFDC2626),
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFFE5E7EB)),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                      children: [
                        // Spoken Languages
                        Text(
                          'Spoken Languages',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF111111),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _availableLanguages.map((lang) {
                            final isSel = tempLanguages.contains(lang);
                            return FilterChip(
                              label: Text(lang),
                              selected: isSel,
                              onSelected: (val) {
                                setSheetState(() {
                                  if (val) {
                                    tempLanguages.add(lang);
                                  } else {
                                    tempLanguages.remove(lang);
                                  }
                                });
                              },
                              selectedColor: LinkUpTheme.palePink,
                              checkmarkColor: LinkUpTheme.primaryTeal,
                              labelStyle: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                                color: isSel ? LinkUpTheme.primaryTeal : const Color(0xFF4B5563),
                              ),
                              backgroundColor: const Color(0xFFF9FAFB),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(
                                  color: isSel ? LinkUpTheme.primaryTeal : const Color(0xFFE5E7EB),
                                ),
                              ),
                            );
                          }).toList(),
                        ),

                        const SizedBox(height: 24),

                        // Gender Filter
                        Text(
                          'Creator Gender',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: LinkUpTheme.darkSlate,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: ['All', 'Female', 'Male'].map((g) {
                            final isSel = tempGender == g;
                            return ChoiceChip(
                              label: Text(g),
                              selected: isSel,
                              onSelected: (val) {
                                if (val) setSheetState(() => tempGender = g);
                              },
                              selectedColor: LinkUpTheme.primaryTeal,
                              labelStyle: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                                color: isSel ? Colors.white : const Color(0xFF4B5563),
                              ),
                              backgroundColor: const Color(0xFFF9FAFB),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(
                                  color: isSel ? LinkUpTheme.primaryTeal : const Color(0xFFE5E7EB),
                                ),
                              ),
                            );
                          }).toList(),
                        ),

                        const SizedBox(height: 24),

                        // Age Range
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Age Range',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: LinkUpTheme.darkSlate,
                              ),
                            ),
                            Text(
                              '${tempAgeRange.start.toInt()} - ${tempAgeRange.end.toInt()} yrs',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: LinkUpTheme.primaryTeal,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        RangeSlider(
                          values: tempAgeRange,
                          min: 18,
                          max: 60,
                          divisions: 42,
                          activeColor: LinkUpTheme.primaryTeal,
                          inactiveColor: const Color(0xFFCEF1EB),
                          labels: RangeLabels(
                            '${tempAgeRange.start.toInt()}',
                            '${tempAgeRange.end.toInt()}',
                          ),
                          onChanged: (values) {
                            setSheetState(() => tempAgeRange = values);
                          },
                        ),

                        const SizedBox(height: 18),

                        // Verified Only Switch
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          activeThumbColor: const Color(0xFF4285FF),
                          title: Row(
                            children: [
                              const Icon(Icons.verified_rounded, color: Color(0xFF4285FF), size: 20),
                              const SizedBox(width: 8),
                              Text(
                                'Verified Creators Only',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF111111),
                                ),
                              ),
                            ],
                          ),
                          subtitle: Text(
                            'Show only identity-verified profiles',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              color: const Color(0xFF6B7280),
                            ),
                          ),
                          value: tempVerifiedOnly,
                          onChanged: (v) {
                            setSheetState(() => tempVerifiedOnly = v);
                          },
                        ),

                        const Divider(height: 20, color: Color(0xFFE5E7EB)),

                        // Online Only Switch
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          activeThumbColor: const Color(0xFF10B981),
                          title: Row(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF10B981),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Online Now Only',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF111111),
                                ),
                              ),
                            ],
                          ),
                          subtitle: Text(
                            'Show creators currently active for instant interaction',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              color: const Color(0xFF6B7280),
                            ),
                          ),
                          value: tempOnlineOnly,
                          onChanged: (v) {
                            setSheetState(() => tempOnlineOnly = v);
                          },
                        ),

                        const SizedBox(height: 28),

                        // Apply Button
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: ElevatedButton(
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              setState(() {
                                _selectedLanguages.clear();
                                _selectedLanguages.addAll(tempLanguages);
                                _selectedGender = tempGender;
                                _ageRange = tempAgeRange;
                                _verifiedOnly = tempVerifiedOnly;
                                _onlineOnly = tempOnlineOnly;
                              });
                              Navigator.pop(ctx);
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: LinkUpTheme.primaryTeal,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            ),
                            child: Text(
                              'Apply Filters',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _resetAllFilters() {
    setState(() {
      _searchController.clear();
      _selectedCountry = 'All Countries';
      _selectedCategory = 'Featured';
      _selectedLanguages.clear();
      _selectedGender = 'All';
      _ageRange = const RangeValues(18, 50);
      _verifiedOnly = false;
      _onlineOnly = false;
    });
  }

  String _formatLikesCount(int count) {
    if (count <= 0) return '0 likes';
    if (count == 1) return '1 like';
    return '$count likes';
  }

  void _toggleLike(Map<String, dynamic> creator) {
    final id = creator['id']?.toString() ?? '';
    final currentLikes = (creator['likes'] as num?)?.toInt() ?? 0;
    HapticFeedback.lightImpact();
    AppState.instance.toggleLikeCreator(id);
    final isLiked = AppState.instance.isCreatorLiked(id);
    setState(() {
      creator['isLiked'] = isLiked;
      creator['likes'] = AppState.instance.getCreatorLikeCount(id, initialCount: currentLikes);
    });
  }

  void _toggleSave(Map<String, dynamic> creator) {
    final id = creator['id']?.toString() ?? '';
    HapticFeedback.lightImpact();
    AppState.instance.toggleSaveCreator(id);
    final isSaved = AppState.instance.isCreatorSaved(id);
    setState(() {
      creator['isSaved'] = isSaved;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isSaved ? 'Saved to bookmarks' : 'Removed from bookmarks',
          style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w600),
        ),
        backgroundColor: LinkUpTheme.darkSlate,
        duration: const Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Colors.white,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
    );

    final appState = AppState.instance;

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: appState,
          builder: (context, _) {
            switch (_currentTabIndex) {
              case 0:
                return _buildHomeTab(context, appState);
              case 1:
                return VideoCallsScreen(
                  onDiscoverTapped: () => setState(() => _currentTabIndex = 0),
                );
              case 2:
                return const WalletScreen();
              case 3:
                return const ProfileSelfScreen();
              default:
                return _buildHomeTab(context, appState);
            }
          },
        ),
      ),
      bottomNavigationBar: _buildBottomNavigationBar(),
    );
  }

  // ===========================================================
  // TAB 1: MAIN HOME TAB (Instagram-Style Feed + LinkUp Design)
  // ===========================================================
  Widget _buildHomeTab(BuildContext context, AppState appState) {
    final filtered = _filteredCreators;

    return RefreshIndicator(
      color: LinkUpTheme.primaryTeal,
      onRefresh: () async {
        await appState.syncCreatorsFromBackend();
        if (mounted) setState(() {});
      },
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        slivers: [
          // Hero Curved Gradient Header Card with Brand Logo, Greeting & Pill Search Bar
          SliverToBoxAdapter(
            child: _buildHeroGradientHeader(context, appState),
          ),

          if (_showCallPermissionBanner && !_permissionBannerDismissed)
            SliverToBoxAdapter(
              child: _buildCallPermissionBanner(),
            ),

          const SliverToBoxAdapter(child: SizedBox(height: 12)),

          // Category Tabs: Featured, Top Rated, Trending, Recommended, Live Now
          SliverToBoxAdapter(
            child: Container(
              height: 42,
              margin: const EdgeInsets.only(top: 8, bottom: 12),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: _categories.length,
                separatorBuilder: (context, index) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final cat = _categories[index];
                  final isSelected = _selectedCategory == cat;
                  final isLiveNow = cat == 'Live Now';

                  return GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      setState(() => _selectedCategory = cat);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: isSelected ? LinkUpTheme.primaryTeal : const Color(0xFFF9FAFB),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isSelected ? LinkUpTheme.primaryTeal : const Color(0xFFE5E7EB),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isLiveNow) ...[
                            Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.only(right: 6),
                              decoration: BoxDecoration(
                                color: isSelected ? Colors.white : const Color(0xFF10B981),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                          Text(
                            cat,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                              color: isSelected ? Colors.white : LinkUpTheme.darkSlate,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),



          // Feed Header: "Discover Creators" + Active Count + Filter Trigger
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Text(
                        'Discover Creators',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: LinkUpTheme.darkSlate,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: LinkUpTheme.palePink,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${filtered.length} Creators',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: LinkUpTheme.primaryTeal,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_activeFiltersCount > 0)
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        _resetAllFilters();
                      },
                      child: Text(
                        'Clear Filters',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFDC2626),
                        ),
                      ),
                    )
                  else
                    GestureDetector(
                      onTap: _showAdvancedFiltersSheet,
                      child: const Icon(Icons.tune_rounded, color: LinkUpTheme.darkSlate, size: 20),
                    ),
                ],
              ),
            ),
          ),

          if (appState.showWelcomeBonusBanner)
            SliverToBoxAdapter(
              child: _buildWelcomeBonusBanner(appState),
            ),

          // Instagram-Style Vertical Scrolling Profiles Feed, Skeleton Loader, or Empty State
          if (filtered.isEmpty && appState.isSyncingCreators)
            SliverList(
              delegate: SliverChildListDelegate([
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: LinkUpTheme.primaryTeal,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Finding creators near you...',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                for (int i = 0; i < 3; i++)
                  Container(
                    margin: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                    height: 360,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Container(
                            decoration: const BoxDecoration(
                              color: Color(0xFFE2E8F0),
                              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 140,
                                height: 16,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE2E8F0),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Container(
                                width: 96,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE2E8F0),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 80),
              ]),
            )
          else if (filtered.isEmpty && appState.creatorsSyncFailed)
            SliverToBoxAdapter(
              child: Container(
                margin: const EdgeInsets.fromLTRB(20, 20, 20, 100),
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: const BoxDecoration(
                        color: Color(0xFFFEF2F2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.cloud_off_rounded,
                        size: 38,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Couldn\'t Load Creators',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: LinkUpTheme.darkSlate,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Looks like there\'s a connection hiccup. Please check your internet and try again.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        color: const Color(0xFF6B7280),
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton.icon(
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        AppState.instance.syncCreatorsFromBackend();
                      },
                      icon: const Icon(Icons.refresh_rounded, color: Colors.white, size: 18),
                      label: Text(
                        'Try Again',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: LinkUpTheme.primaryTeal,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (filtered.isEmpty)
            SliverToBoxAdapter(
              child: Container(
                margin: const EdgeInsets.fromLTRB(20, 20, 20, 100),
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: const BoxDecoration(
                        color: LinkUpTheme.palePink,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _activeFiltersCount > 0 ? Icons.filter_alt_off_rounded : Icons.explore_outlined,
                        size: 40,
                        color: LinkUpTheme.primaryTeal,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _activeFiltersCount > 0
                          ? 'No Matching Creators'
                          : (appState.isCreator
                              ? 'You\'re Live in Creator Discovery'
                              : 'No Active Creators Yet'),
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: LinkUpTheme.darkSlate,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _activeFiltersCount > 0
                          ? 'We couldn\'t find anyone matching your current search or filters. Try clearing a filter to see more creators.'
                          : (appState.isCreator
                              ? 'Your creator card is hidden from your own feed. Other creators appear here as they join, and you can manage your live status in Creator Studio.'
                              : 'Be the first verified Creator on LinkUp! Set up your profile to start connecting and earning on live 1-on-1 sessions.'),
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        color: const Color(0xFF6B7280),
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (_activeFiltersCount > 0)
                      ElevatedButton.icon(
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          _resetAllFilters();
                        },
                        icon: const Icon(Icons.clear_all_rounded, color: Colors.white, size: 18),
                        label: Text(
                          'Clear All Filters',
                          style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: LinkUpTheme.primaryTeal,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        ),
                      )
                    else
                      ElevatedButton.icon(
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => appState.isCreator
                                  ? const CreatorStudioScreen()
                                  : const BecomeCreatorScreen(),
                            ),
                          );
                        },
                        icon: Icon(
                          appState.isCreator ? Icons.auto_awesome_rounded : Icons.star_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                        label: Text(
                          appState.isCreator ? 'Open Creator Studio' : 'Become a Creator',
                          style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: LinkUpTheme.primaryTeal,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        ),
                      ),
                  ],
                ),
              ),
            )
          else ...[
            if (appState.creatorsSyncFailed)
              SliverToBoxAdapter(
                child: Container(
                  margin: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.cloud_off_rounded, color: Color(0xFFDC2626), size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Could not refresh live creator feed.',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF991B1B),
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          appState.syncCreatorsFromBackend();
                        },
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          minimumSize: Size.zero,
                        ),
                        child: Text(
                          'Retry',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFFDC2626),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final creator = filtered[index];
                    return _buildInstagramStylePost(creator);
                  },
                  childCount: filtered.length,
                ),
              ),
            ),
          ],
          ],
        ),
      );
  }

  // ==========================================
  // SECTION 3, 4, 5: HERO CURVED GRADIENT HEADER (Harmonized with Pink Background)
  // ==========================================
  Widget _buildHeroGradientHeader(BuildContext context, AppState appState) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        gradient: LinkUpTheme.primaryGradient,
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF007A78).withValues(alpha: 0.35),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: Stack(
          children: [
            // Organic Curved Blob Backgrounds (Harmonized with Mint/Teal Theme)
            Positioned(
              left: -50,
              top: -40,
              child: Container(
                width: 220,
                height: 220,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF004D40).withValues(alpha: 0.65),
                ),
              ),
            ),
            Positioned(
              right: -45,
              top: -35,
              child: Container(
                width: 230,
                height: 230,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF00A896).withValues(alpha: 0.65),
                ),
              ),
            ),
            Positioned(
              left: 50,
              bottom: -60,
              child: Container(
                width: 200,
                height: 200,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF2DD4BF).withValues(alpha: 0.35),
                ),
              ),
            ),

            // Foreground Content
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Top Navigation Bar: Grid icon, LinkUp Text, Country, , Like Logo (No Profile Avatar)
                  Row(
                    children: [
                      // Official LinkUp App Logo (Requested Branding)
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x18000000),
                              blurRadius: 6,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        padding: const EdgeInsets.all(5),
                        child: Image.memory(
                          kAppIconTealBytes,
                          fit: BoxFit.contain,
                        ),
                      ),
                      const SizedBox(width: 8),

                      // LinkUp Brand Logo (Clean, No Heart Icon)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Link',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.5,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            'Up',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.5,
                              color: const Color(0xFFFFD43B),
                            ),
                          ),
                        ],
                      ),

                      const Spacer(),

                      // Creator Studio Button (Only shown if creator; empty for normal users)
                      if (appState.isCreator) ...[
                        GestureDetector(
                          key: const ValueKey('creator_studio_btn'),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const CreatorStudioScreen(),
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
                              ),
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.auto_awesome_rounded,
                                    size: 13, color: Colors.white),
                                const SizedBox(width: 4),
                                Text(
                                  'Studio',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],


                      // Diamond Badge
                      GestureDetector(
                        key: const ValueKey('header_diamond_badge'),
                        onTap: () {
                          HapticFeedback.lightImpact();
                          RechargePackagesSheet.show(context);
                        },
                        child: Container(
                          key: const ValueKey('recharge_diamonds_btn'),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x18000000),
                                blurRadius: 6,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CoinIcon(size: 14),
                              const SizedBox(width: 4),
                              Text(
                                '${appState.availableCoins}',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF111111),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(width: 6),

                      // Like & Saved Activity Button (Opens LikedSavedScreen with badge counter)
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => LikedSavedScreen(
                                initialTabIndex: appState.unreadNotificationCount > 0 ? 2 : 0,
                              ),
                            ),
                          );
                        },
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.22),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.4),
                                ),
                              ),
                              child: const Center(
                                child: Icon(
                                  Icons.favorite_rounded,
                                  size: 19,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            if (appState.unreadNotificationCount > 0 ||
                                appState.likedCount > 0 ||
                                appState.savedCount > 0)
                              Positioned(
                                top: -3,
                                right: -3,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEF4444),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: Colors.white, width: 1.5),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x33000000),
                                        blurRadius: 4,
                                        offset: Offset(0, 1),
                                      ),
                                    ],
                                  ),
                                  constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                                  child: Center(
                                    child: Text(
                                      appState.unreadNotificationCount > 0
                                          ? '${appState.unreadNotificationCount > 99 ? '99+' : appState.unreadNotificationCount}'
                                          : '${appState.likedCount + appState.savedCount}',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white,
                                        height: 1.0,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 18),

                  // Greeting Section: "Hey, Pradeep" (No Emoji) + Subtitle with Diamonds
                  Text(
                    'Hey, ${appState.userName}',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Discover your next connection · Recharge Diamonds',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: Colors.white.withValues(alpha: 0.88),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Rounded Pill Search Bar (inside the gradient card)
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x18000000),
                          blurRadius: 12,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.search_rounded,
                          color: Color(0xFF007A78),
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            onChanged: (_) => setState(() {}),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF111111),
                            ),
                            decoration: InputDecoration(
                              hintText: 'Search creators by name...',
                              hintStyle: GoogleFonts.plusJakartaSans(
                                fontSize: 13.5,
                                color: const Color(0xFF9CA3AF),
                                fontWeight: FontWeight.w500,
                              ),
                              border: InputBorder.none,
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                        if (_searchController.text.isNotEmpty)
                          GestureDetector(
                            onTap: () {
                              _searchController.clear();
                              setState(() {});
                            },
                            child: const Icon(
                              Icons.close_rounded,
                              color: Colors.grey,
                              size: 19,
                            ),
                          )
                        else
                          GestureDetector(
                            onTap: _showAdvancedFiltersSheet,
                            child: const Icon(
                              Icons.tune_rounded,
                              color: Color(0xFF007A78),
                              size: 19,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // INSTAGRAM-STYLE POST FOR EACH CREATOR
  // ==========================================
  Widget _buildInstagramStylePost(Map<String, dynamic> creator) {
    final id = creator['id']?.toString() ?? '';
    final bool isLiked = AppState.instance.isCreatorLiked(id) || ((creator['isLiked'] as bool?) ?? false);
    final bool isSaved = AppState.instance.isCreatorSaved(id) || ((creator['isSaved'] as bool?) ?? false);
    final bool isOnline = (creator['isOnline'] as bool?) ?? false;
    final bool isBusy = (creator['isBusy'] as bool?) ?? false;
    final Color statusColor = !isOnline
        ? const Color(0xFF9CA3AF)
        : (isBusy ? const Color(0xFFF59E0B) : const Color(0xFF10B981));
    final String statusLabel = !isOnline
        ? 'Offline'
        : (isBusy ? 'Busy on Call' : 'Live Online');
    final creatorModel = _convertToCreatorModel(creator);

    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE5E7EB)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Post Header (Avatar with online dot, Name, Profession, Follow Button)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => _openCreatorProfile(creator),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: LinkUpTheme.primaryTeal, width: 2),
                        ),
                        child: ClipOval(
                          child: AppImage(
                            path: creator['avatar']?.toString(),
                            width: 42,
                            height: 42,
                            fit: BoxFit.cover,
                            errorWidget: Container(
                              width: 42,
                              height: 42,
                              color: const Color(0xFFE5F7F4),
                              child: Center(
                                child: Text(
                                  (creator['name']?.toString() ?? 'C').isNotEmpty
                                      ? creator['name'].toString()[0].toUpperCase()
                                      : 'C',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontWeight: FontWeight.w800,
                                    color: LinkUpTheme.primaryTeal,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 0,
                        right: 0,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: statusColor,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GestureDetector(
                    onTap: () => _openCreatorProfile(creator),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                '${creator['name']}, ${creator['age']}',
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: LinkUpTheme.darkSlate,
                                ),
                              ),
                            ),
                            if (creator['isVerified'] == true) ...[
                              const SizedBox(width: 4),
                              const Icon(Icons.verified_rounded, color: Color(0xFF4285FF), size: 16),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${creator['profession']} · ${creator['location']}',
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  color: const Color(0xFF64748B),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: statusColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                statusLabel,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: !isOnline
                                      ? const Color(0xFF6B7280)
                                      : (isBusy ? const Color(0xFFB45309) : const Color(0xFF047857)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                IconButton(
                  icon: const Icon(Icons.more_vert_rounded, color: LinkUpTheme.darkSlate, size: 20),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: () => CreatorProfileSheet.show(context, creatorModel),
                ),
              ],
            ),
          ),

          // Main Media: Single 1st Uploaded Photo (No swipe carousel, no 2km badge, no counter)
          CreatorMediaCard(
            image: (creator['image'] as String?) ?? (creator['photoUrl'] as String?) ?? '',
            rating: creator['rating'] as String? ?? 'New',
            onTap: () => _openCreatorProfile(creator),
            onDoubleTap: () => _toggleLike(creator),
          ),

          // Action Row (Like, Chat, Book Video Call CTA, Save)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Row(
              children: [
                // Like Button
                IconButton(
                  icon: Icon(
                    isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    color: isLiked ? const Color(0xFFEF4444) : LinkUpTheme.darkSlate,
                    size: 26,
                  ),
                  onPressed: () => _toggleLike(creator),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
                const Spacer(),

                // Save Bookmark Button
                IconButton(
                  icon: Icon(
                    isSaved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                    color: isSaved ? LinkUpTheme.primaryTeal : LinkUpTheme.darkSlate,
                    size: 24,
                  ),
                  onPressed: () => _toggleSave(creator),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),

          // Likes Count (Real synced count, starts at 0, no dummy 100)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              _formatLikesCount((creator['likes'] as int?) ?? 0),
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: LinkUpTheme.darkSlate,
              ),
            ),
          ),

          const SizedBox(height: 6),

          // Caption & Description
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: RichText(
              text: TextSpan(
                style: GoogleFonts.plusJakartaSans(fontSize: 13, color: LinkUpTheme.darkSlate),
                children: [
                  TextSpan(
                    text: '${creator['name']} ',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  TextSpan(
                    text: creator['caption'],
                    style: const TextStyle(color: Color(0xFF4B5563), height: 1.35),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 8),

          // Tags Row
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 6,
              children: (creator['tags'] as List<dynamic>).map((tag) {
                return Text(
                  '#$tag',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: LinkUpTheme.primaryTeal,
                  ),
                );
              }).toList(),
            ),
          ),

          const SizedBox(height: 8),

          // View Full Profile & Services Link
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GestureDetector(
              onTap: () => _openCreatorProfile(creator),
              child: Row(
                children: [
                  Text(
                    'View Profile →',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      color: LinkUpTheme.primaryTeal,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '(${creator['comments']} reviews & rate card)',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        color: const Color(0xFF94A3B8),
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),
        ],
      ),
    );
  }

  // ==========================================
  // SECTION 13: BOTTOM NAVIGATION BAR (Home, Chat, Wallet, Profile)
  // ==========================================
  Widget _buildBottomNavigationBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: BottomNavigationBar(
        currentIndex: _currentTabIndex,
        onTap: (index) {
          HapticFeedback.lightImpact();
          setState(() => _currentTabIndex = index);
        },
        backgroundColor: Colors.white,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        selectedItemColor: LinkUpTheme.primaryTeal,
        unselectedItemColor: Colors.grey.shade500,
        selectedLabelStyle: GoogleFonts.plusJakartaSans(
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
        unselectedLabelStyle: GoogleFonts.plusJakartaSans(
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.explore_outlined),
            activeIcon: Icon(Icons.explore_rounded),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.videocam_outlined),
            activeIcon: Icon(Icons.videocam_rounded),
            label: 'Video Calls',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.account_balance_wallet_outlined),
            activeIcon: Icon(Icons.account_balance_wallet_rounded),
            label: 'Wallet',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person_outline_rounded),
            activeIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    ),
  );
}

  Widget _buildWelcomeBonusBanner(AppState appState) {
    final bonusCoins = appState.welcomeBonusAmount;
    final claiming = appState.isClaimingWelcomeBonus;

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 4, 20, 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFF0FDFA), Color(0xFFECFDF5)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF99F6E4)),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: const Color(0xFF111111),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.card_giftcard_rounded,
              color: Color(0xFFFBBF24),
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$bonusCoins Free Coins Bonus',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: LinkUpTheme.darkSlate,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'New user gift — claim $bonusCoins coins now!',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF475569),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ElevatedButton(
            onPressed: claiming
                ? null
                : () async {
                    HapticFeedback.lightImpact();
                    final res = await appState.claimWelcomeBonus();
                    if (!mounted) return;
                    final ok = res['success'] == true;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          ok
                              ? '$bonusCoins Welcome Bonus coins added to your wallet!'
                              : (res['error']?.toString() ?? 'Could not claim bonus.'),
                        ),
                        backgroundColor:
                            ok ? LinkUpTheme.primaryTeal : const Color(0xFFDC2626),
                      ),
                    );
                  },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF111111),
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            child: claiming
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    'Claim',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class CreatorMediaCard extends StatelessWidget {
  final String image;
  final String rating;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;

  const CreatorMediaCard({
    super.key,
    required this.image,
    required this.rating,
    required this.onTap,
    required this.onDoubleTap,
  });

  @override
  Widget build(BuildContext context) {
    final validImage = image.trim().isNotEmpty
        ? CreatorModel.sanitizeImageUrl(image.trim())
        : '';

    return GestureDetector(
      onDoubleTap: onDoubleTap,
      onTap: onTap,
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: AspectRatio(
              aspectRatio: 1.05,
              child: validImage.isEmpty
                  ? Container(
                      color: const Color(0xFFE5F7F4),
                      child: const Center(
                        child: Icon(Icons.person, size: 64, color: LinkUpTheme.primaryTeal),
                      ),
                    )
                  : AppImage(
                      path: validImage,
                      fit: BoxFit.cover,
                      placeholder: Container(
                        color: const Color(0xFFE5F7F4),
                        child: const Center(
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: LinkUpTheme.primaryTeal,
                            ),
                          ),
                        ),
                      ),
                      errorWidget: Container(
                        color: const Color(0xFFE5F7F4),
                        child: const Center(
                          child: Icon(Icons.person, size: 64, color: LinkUpTheme.primaryTeal),
                        ),
                      ),
                    ),
            ),
          ),

          // Bottom Left Rating Pill
          Positioned(
            bottom: 14,
            left: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.star_rounded, color: Color(0xFFFFD43B), size: 15),
                  const SizedBox(width: 4),
                  Text(
                    rating,
                    style: GoogleFonts.plusJakartaSans(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Backward-compatible wrapper for CreatorMediaCarousel
class CreatorMediaCarousel extends StatelessWidget {
  final List<String> photos;
  final String distance;
  final String rating;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;

  const CreatorMediaCarousel({
    super.key,
    required this.photos,
    required this.distance,
    required this.rating,
    required this.onTap,
    required this.onDoubleTap,
  });

  @override
  Widget build(BuildContext context) {
    final firstPhoto = photos.isNotEmpty ? photos.first : '';
    return CreatorMediaCard(
      image: firstPhoto,
      rating: rating,
      onTap: onTap,
      onDoubleTap: onDoubleTap,
    );
  }
}
