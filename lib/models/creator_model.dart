class CreatorModel {
  final String id;
  final String? userId;
  final String name;
  final int age;
  final String photoUrl;
  final List<String> galleryPhotos;
  final bool isOnline;
  final bool isVerified;
  final bool isActive;
  final String bio;
  final int diamondsPerMin;
  final String location;
  final List<String> tags;
  final List<String> languages;
  final double rating;
  final int reviewCount;
  final String statusText;
  final String profession;
  final String followers;
  final String responseTime;
  final String tier; // Silver, Gold, Premium, VIP
  final int photoPrice;
  final int videoGreetingPrice;
  final int voiceCallPrice;
  final int videoCallPrice;
  final int effectiveRatePerMin;
  final int originalRatePerMin;
  final bool isHappyHour;
  final DateTime? happyHourEndsAt;
  final bool isBoosted;
  final DateTime? boostUntil;

  const CreatorModel({
    required this.id,
    this.userId,
    required this.name,
    required this.age,
    required this.photoUrl,
    this.galleryPhotos = const [],
    this.isOnline = true,
    this.isVerified = true,
    this.isActive = true,
    this.bio = 'Fashion designer and visual storyteller. Living between art galleries, vintage boutiques, and rooftop coffee shops.',
    this.diamondsPerMin = 50,
    this.location = 'Bandra, Mumbai',
    this.tags = const ['Fashion', 'PastelAesthetic', 'Coffee', 'Art'],
    this.languages = const ['English', 'Tamil', 'Hindi'],
    this.rating = 0.0,
    this.reviewCount = 0,
    this.statusText = 'Online',
    this.profession = 'Fashion Designer',
    this.followers = '0',
    this.responseTime = 'Under 5m',
    this.tier = 'VIP',
    this.photoPrice = 200,
    this.videoGreetingPrice = 400,
    this.voiceCallPrice = 300,
    this.videoCallPrice = 500,
    this.effectiveRatePerMin = 50,
    this.originalRatePerMin = 50,
    this.isHappyHour = false,
    this.happyHourEndsAt,
    this.isBoosted = false,
    this.boostUntil,
  });

  static String sanitizeImageUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return '';

    // If URL already starts with http/https, use it as-is (e.g., Supabase Storage public URLs).
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }

    // Legacy relative paths (e.g., /uploads/...)
    if (trimmed.startsWith('/')) {
      return 'https://linkup-jwzs.onrender.com$trimmed';
    }
    return 'https://linkup-jwzs.onrender.com/$trimmed';
  }

  factory CreatorModel.fromJson(Map<String, dynamic> json) {
    final rawPhoto = (json['photoUrl'] as String?) ??
        (json['image'] as String?) ??
        (json['avatar'] as String?) ??
        (json['photo'] as String?) ??
        '';
    final photo = sanitizeImageUrl(rawPhoto);
    List<String> gallery = [];
    if (json['galleryPhotos'] is List) {
      gallery = (json['galleryPhotos'] as List)
          .map((e) => sanitizeImageUrl(e.toString()))
          .where((e) => e.isNotEmpty)
          .toList();
    }
    if (gallery.isEmpty && photo.isNotEmpty) {
      gallery = [photo];
    } else if (photo.isNotEmpty && !gallery.contains(photo)) {
      gallery.insert(0, photo);
    }

    return CreatorModel(
      id: json['id'] ?? '',
      userId: json['userId'],
      name: json['name'] ?? 'Creator',
      age: json['age'] ?? 23,
      photoUrl: photo,
      galleryPhotos: gallery,
      isOnline: json['isOnline'] ?? true,
      isVerified: json['isVerified'] ?? true,
      isActive: json['isActive'] ?? true,
      bio: json['bio'] ?? '',
      diamondsPerMin: json['diamondsPerMin'] ?? json['videoCallPrice'] ?? 50,
      location: json['location'] ?? 'Mumbai, India',
      tags: json['tags'] != null ? List<String>.from(json['tags']) : const ['Fashion', 'Lifestyle'],
      languages: json['languages'] != null ? List<String>.from(json['languages']) : const ['English', 'Hindi'],
      rating: (json['rating'] is num && (json['reviewCount'] ?? 0) > 0)
          ? (json['rating'] as num).toDouble()
          : 0.0,
      reviewCount: (json['reviewCount'] as num?)?.toInt() ?? 0,
      statusText: (json['isOnline'] == true) ? 'Online' : 'Offline',
      profession: json['profession'] ?? 'Creator',
      followers: json['followers']?.toString() ?? '0',
      responseTime: json['responseTime'] ?? 'Under 5m',
      tier: json['tier'] ?? 'VIP',
      photoPrice: json['photoPrice'] ?? 200,
      videoGreetingPrice: json['videoGreetingPrice'] ?? 400,
      voiceCallPrice: json['voiceCallPrice'] ?? 300,
      videoCallPrice: json['videoCallPrice'] ?? 500,
      effectiveRatePerMin: (json['effectiveRatePerMin'] as num?)?.toInt() ??
          (json['videoCallPrice'] as num?)?.toInt() ??
          (json['diamondsPerMin'] as num?)?.toInt() ??
          50,
      originalRatePerMin: (json['originalRatePerMin'] as num?)?.toInt() ??
          (json['videoCallPrice'] as num?)?.toInt() ??
          (json['diamondsPerMin'] as num?)?.toInt() ??
          50,
      isHappyHour: json['isHappyHour'] == true,
      happyHourEndsAt: json['happyHourEndsAt'] != null
          ? DateTime.tryParse(json['happyHourEndsAt'].toString())
          : null,
      isBoosted: json['isBoosted'] == true,
      boostUntil: json['boostUntil'] != null
          ? DateTime.tryParse(json['boostUntil'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'userId': userId,
      'name': name,
      'age': age,
      'photoUrl': photoUrl,
      'galleryPhotos': galleryPhotos,
      'bio': bio,
      'location': location,
      'isOnline': isOnline,
      'isActive': isActive,
      'isVerified': isVerified,
      'diamondsPerMin': diamondsPerMin,
      'tags': tags,
      'languages': languages,
      'rating': rating,
      'reviewCount': reviewCount,
      'profession': profession,
      'followers': followers,
      'responseTime': responseTime,
      'tier': tier,
      'photoPrice': photoPrice,
      'videoGreetingPrice': videoGreetingPrice,
      'voiceCallPrice': voiceCallPrice,
      'videoCallPrice': videoCallPrice,
      'effectiveRatePerMin': effectiveRatePerMin,
      'originalRatePerMin': originalRatePerMin,
      'isHappyHour': isHappyHour,
      'happyHourEndsAt': happyHourEndsAt?.toIso8601String(),
      'isBoosted': isBoosted,
      'boostUntil': boostUntil?.toIso8601String(),
    };
  }
}
