class AppUser {
  const AppUser({
    required this.id,
    required this.isGuest,
    this.displayName,
    this.email,
    this.photoUrl,
    this.firebaseUid,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final bool isGuest;
  final String? displayName;
  final String? email;
  final String? photoUrl;
  final String? firebaseUid;
  final DateTime createdAt;
  final DateTime updatedAt;

  AppUser copyWith({
    String? id,
    bool? isGuest,
    String? displayName,
    String? email,
    String? photoUrl,
    String? firebaseUid,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return AppUser(
      id: id ?? this.id,
      isGuest: isGuest ?? this.isGuest,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      photoUrl: photoUrl ?? this.photoUrl,
      firebaseUid: firebaseUid ?? this.firebaseUid,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'is_guest': isGuest ? 1 : 0,
        'display_name': displayName,
        'email': email,
        'photo_url': photoUrl,
        'firebase_uid': firebaseUid,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory AppUser.fromMap(Map<String, dynamic> map) => AppUser(
        id: map['id'] as String,
        isGuest: (map['is_guest'] as int? ?? 1) == 1,
        displayName: map['display_name'] as String?,
        email: map['email'] as String?,
        photoUrl: map['photo_url'] as String?,
        firebaseUid: map['firebase_uid'] as String?,
        createdAt: DateTime.parse(map['created_at'] as String),
        updatedAt: DateTime.parse(map['updated_at'] as String),
      );
}
