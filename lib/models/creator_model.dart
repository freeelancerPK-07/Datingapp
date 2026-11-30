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
    this.rating = 4.9,
    this.reviewCount = 128,
    this.statusText = 'Online',
    this.profession = 'Fashion Designer',
    this.followers = '0',
    this.responseTime = 'Under 5m',
    this.tier = 'VIP',
    this.photoPrice = 200,
    this.videoGreetingPrice = 400,
    this.voiceCallPrice = 300,
    this.videoCallPrice = 500,
  });

  static String sanitizeImageUrl(String url) {
    var trimmed = url.trim();
    if (trimmed.isEmpty) return '';

    // If it points to an /uploads/ path on any host (local IP, localhost, render, or relative)
    if (trimmed.contains('/uploads/')) {
      final uploadIndex = trimmed.indexOf('/uploads/');
      final relativePath = trimmed.substring(uploadIndex);
      return 'https://linkup-jwzs.onrender.com$relativePath';
    }

    if (trimmed.startsWith('http://linkup-jwzs.onrender.com')) {
      return trimmed.replaceFirst('http://', 'https://');
    }

    if (trimmed.startsWith('http://') &&
        !trimmed.contains('localhost') &&
        !trimmed.contains('10.0.2.2') &&
        !trimmed.contains('127.0.0.1')) {
      return trimmed.replaceFirst('http://', 'https://');
    }
    return trimmed;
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
      rating: (json['rating'] is num) ? (json['rating'] as num).toDouble() : 4.9,
      reviewCount: json['reviewCount'] ?? 100,
      statusText: (json['isOnline'] == true) ? 'Online' : 'Offline',
      profession: json['profession'] ?? 'Creator',
      followers: json['followers']?.toString() ?? '0',
      responseTime: json['responseTime'] ?? 'Under 5m',
      tier: json['tier'] ?? 'VIP',
      photoPrice: json['photoPrice'] ?? 200,
      videoGreetingPrice: json['videoGreetingPrice'] ?? 400,
      voiceCallPrice: json['voiceCallPrice'] ?? 300,
      videoCallPrice: json['videoCallPrice'] ?? 500,
    );
  }
}
