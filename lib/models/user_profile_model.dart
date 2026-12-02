import 'dart:convert';

/// Complete User Profile Data Model for LinkUp Dating App Onboarding & Profile
class UserProfile {
  final String name;
  final DateTime? dob;
  final int? explicitAge;
  final String gender; // 'Male', 'Female', 'Other'
  final String photoUrl;
  final List<String> galleryPhotos; // 4 to 6 photos
  final String bio;
  final List<String> interests;
  final List<String> languages;
  final String city;
  final String state;
  final String country;
  final String lookingFor; // 'Friendship', 'Dating', 'Long-term', 'Casual chat'
  final String height; // e.g. "5' 10\" (178 cm)"
  final String job; // e.g. "UI/UX Designer"
  final String work;
  final String education; // e.g. "B.Tech Computer Science"
  final String instagram; // e.g. "pradeep.design"
  final double rating;
  final int reviewCount;
  final List<Map<String, String>> prompts; // Interactive profile question + answer list
  final bool isVerified;
  final bool hideOnlineStatus;
  final bool hideDistance;
  final List<String> blockedUsers;
  final String appLanguage;
  final bool notificationsEnabled;
  final bool cameraEnabled;
  final bool microphoneEnabled;
  final bool profileCompleted;
  final int currentStep; // 1 to 10 for draft resume

  const UserProfile({
    this.name = '',
    this.dob,
    this.explicitAge,
    this.gender = '',
    this.photoUrl = '',
    this.galleryPhotos = const [],
    this.bio = '',
    this.interests = const [],
    this.languages = const [],
    this.city = '',
    this.state = '',
    this.country = 'India',
    this.lookingFor = 'Friendship',
    this.height = '',
    this.job = '',
    this.work = '',
    this.education = '',
    this.instagram = '',
    this.rating = 5.0,
    this.reviewCount = 0,
    this.prompts = const [],
    this.isVerified = true,
    this.hideOnlineStatus = false,
    this.hideDistance = false,
    this.blockedUsers = const [],
    this.appLanguage = 'English',
    this.notificationsEnabled = true,
    this.cameraEnabled = true,
    this.microphoneEnabled = true,
    this.profileCompleted = false,
    this.currentStep = 1,
  });

  /// Computes real age from explicitAge or Date of Birth
  int get age {
    if (explicitAge != null && explicitAge! > 0) return explicitAge!;
    if (dob == null) return 0;
    final now = DateTime.now();
    int calculatedAge = now.year - dob!.year;
    if (now.month < dob!.month || (now.month == dob!.month && now.day < dob!.day)) {
      calculatedAge--;
    }
    return calculatedAge;
  }

  /// 18+ Age Validation (Dating app safety compliance)
  bool get isAdult => age >= 18;

  /// Validation status for each onboarding step
  bool isStepValid(int step) {
    switch (step) {
      case 1: // Name: 2-30 chars, no digits/emoji
        final trimmed = name.trim();
        return trimmed.length >= 2 &&
            trimmed.length <= 30 &&
            RegExp(r"^[a-zA-Z\s.'-]+$").hasMatch(trimmed);
      case 2: // Birthday: 18+ required
        return dob != null && isAdult;
      case 3: // Gender: Male, Female, Other
        return gender.isNotEmpty;
      case 4: // Profile photo: 1 required
        return photoUrl.isNotEmpty;
      case 5: // Bio: Optional / skippable (max 150 chars)
        return bio.length <= 150;
      case 6: // Interests: min 3, max 8
        return interests.length >= 3 && interests.length <= 8;
      case 7: // Languages: min 1
        return languages.isNotEmpty;
      case 8: // Location: City & State required
        return city.trim().isNotEmpty;
      case 9: // Permissions: Informational / configurable
        return true;
      case 10: // All set summary
        return true;
      default:
        return false;
    }
  }

  UserProfile copyWith({
    String? name,
    DateTime? dob,
    int? explicitAge,
    String? gender,
    String? photoUrl,
    List<String>? galleryPhotos,
    String? bio,
    List<String>? interests,
    List<String>? languages,
    String? city,
    String? state,
    String? country,
    String? lookingFor,
    String? height,
    String? job,
    String? work,
    String? education,
    String? instagram,
    double? rating,
    int? reviewCount,
    List<Map<String, String>>? prompts,
    bool? isVerified,
    bool? hideOnlineStatus,
    bool? hideDistance,
    List<String>? blockedUsers,
    String? appLanguage,
    bool? notificationsEnabled,
    bool? cameraEnabled,
    bool? microphoneEnabled,
    bool? profileCompleted,
    int? currentStep,
  }) {
    return UserProfile(
      name: name ?? this.name,
      dob: dob ?? this.dob,
      explicitAge: explicitAge ?? this.explicitAge,
      gender: gender ?? this.gender,
      photoUrl: photoUrl ?? this.photoUrl,
      galleryPhotos: galleryPhotos ?? this.galleryPhotos,
      bio: bio ?? this.bio,
      interests: interests ?? this.interests,
      languages: languages ?? this.languages,
      city: city ?? this.city,
      state: state ?? this.state,
      country: country ?? this.country,
      lookingFor: lookingFor ?? this.lookingFor,
      height: height ?? this.height,
      job: job ?? this.job,
      work: work ?? this.work,
      education: education ?? this.education,
      instagram: instagram ?? this.instagram,
      rating: rating ?? this.rating,
      reviewCount: reviewCount ?? this.reviewCount,
      prompts: prompts ?? this.prompts,
      isVerified: isVerified ?? this.isVerified,
      hideOnlineStatus: hideOnlineStatus ?? this.hideOnlineStatus,
      hideDistance: hideDistance ?? this.hideDistance,
      blockedUsers: blockedUsers ?? this.blockedUsers,
      appLanguage: appLanguage ?? this.appLanguage,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      cameraEnabled: cameraEnabled ?? this.cameraEnabled,
      microphoneEnabled: microphoneEnabled ?? this.microphoneEnabled,
      profileCompleted: profileCompleted ?? this.profileCompleted,
      currentStep: currentStep ?? this.currentStep,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'dob': dob?.toIso8601String(),
      'age': age > 0 ? age : explicitAge,
      'gender': gender,
      'photoUrl': photoUrl,
      'galleryPhotos': galleryPhotos,
      'bio': bio,
      'interests': interests,
      'languages': languages,
      'city': city,
      'state': state,
      'country': country,
      'lookingFor': lookingFor,
      'height': height,
      'job': job,
      'work': work.isNotEmpty ? work : job,
      'education': education,
      'instagram': instagram,
      'rating': rating,
      'reviewCount': reviewCount,
      'prompts': prompts,
      'isVerified': isVerified,
      'hideOnlineStatus': hideOnlineStatus,
      'hideDistance': hideDistance,
      'blockedUsers': blockedUsers,
      'appLanguage': appLanguage,
      'notificationsEnabled': notificationsEnabled,
      'cameraEnabled': cameraEnabled,
      'microphoneEnabled': microphoneEnabled,
      'profileCompleted': profileCompleted,
      'currentStep': currentStep,
    };
  }

  factory UserProfile.fromMap(Map<String, dynamic> map) {
    final rawPrompts = map['prompts'];
    final List<Map<String, String>> parsedPrompts = [];
    if (rawPrompts is List) {
      for (final item in rawPrompts) {
        if (item is Map) {
          final q = item['question']?.toString().trim() ?? '';
          final a = item['answer']?.toString().trim() ?? '';
          if (q.isNotEmpty && a.isNotEmpty) {
            parsedPrompts.add({'question': q, 'answer': a});
          }
        }
      }
    }

    final parsedAge = map['age'] is int
        ? map['age'] as int
        : int.tryParse(map['age']?.toString() ?? '');
    final parsedWork = (map['work'] as String?) ?? (map['job'] as String?) ?? '';

    return UserProfile(
      name: map['name'] as String? ?? '',
      dob: map['dob'] != null ? DateTime.tryParse(map['dob'].toString()) : null,
      explicitAge: parsedAge,
      gender: map['gender'] as String? ?? '',
      photoUrl: (map['photoUrl'] as String?) ?? (map['avatarUrl'] as String?) ?? '',
      galleryPhotos: List<String>.from(map['galleryPhotos'] as List? ?? const []),
      bio: map['bio'] as String? ?? '',
      interests: List<String>.from(map['interests'] as List? ?? const []),
      languages: List<String>.from(map['languages'] as List? ?? const []),
      city: map['city'] as String? ?? '',
      state: map['state'] as String? ?? '',
      country: map['country'] as String? ?? 'India',
      lookingFor: map['lookingFor'] as String? ?? '',
      height: map['height'] as String? ?? '',
      job: parsedWork,
      work: parsedWork,
      education: map['education'] as String? ?? '',
      instagram: map['instagram'] as String? ?? '',
      rating: (map['rating'] as num?)?.toDouble() ?? 5.0,
      reviewCount: map['reviewCount'] as int? ?? 0,
      prompts: parsedPrompts,
      isVerified: map['isVerified'] as bool? ?? true,
      hideOnlineStatus: map['hideOnlineStatus'] as bool? ?? false,
      hideDistance: map['hideDistance'] as bool? ?? false,
      blockedUsers: List<String>.from(map['blockedUsers'] as List? ?? const []),
      appLanguage: map['appLanguage'] as String? ?? 'English',
      notificationsEnabled: map['notificationsEnabled'] as bool? ?? true,
      cameraEnabled: map['cameraEnabled'] as bool? ?? true,
      microphoneEnabled: map['microphoneEnabled'] as bool? ?? true,
      profileCompleted: map['profileCompleted'] as bool? ?? false,
      currentStep: map['currentStep'] as int? ?? 1,
    );
  }

  String toJson() => jsonEncode(toMap());
  factory UserProfile.fromJson(String source) =>
      UserProfile.fromMap(jsonDecode(source) as Map<String, dynamic>);
}
