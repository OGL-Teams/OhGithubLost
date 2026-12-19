/// L2 中枢级 · GitHub 用户主页 / 组织 DTO（`GET /users/{u}`、`GET /orgs/{o}`）。
///
/// `gh_models.dart` 里的 [GhUser] 是列表里的「轻量用户」（login / 头像 / 类型）；
/// 用户主页还需要 bio、公司、位置、博客、关注数、公开仓库数等字段。这些放这里，
/// 独立成文件——`gh_models.dart` 已在体积基线上，只许降不许涨。
///
/// 解析遵守 `gh_models.dart` 的三条铁律：缺字段给默认值、未知字段留 [raw]、类型不对不硬转。
library;

import 'gh_models.dart';

/// 用户主页资料（`GET /users/{username}`）。
class GhUserProfile extends GhRecord {
  /// 创建。
  const GhUserProfile({
    required this.login,
    required this.id,
    this.name,
    this.avatarUrl,
    this.htmlUrl,
    this.bio,
    this.company,
    this.location,
    this.blog,
    this.twitterUsername,
    this.email,
    this.type = 'User',
    this.publicRepos = 0,
    this.publicGists = 0,
    this.followers = 0,
    this.following = 0,
    this.createdAt,
    this.updatedAt,
    this.hireable = false,
    this.siteAdmin = false,
    this.raw = const <String, dynamic>{},
  });

  /// 由 JSON 构造。
  factory GhUserProfile.fromJson(Map<String, dynamic> json) => GhUserProfile(
        login: GhJson.str(json, 'login'),
        id: GhJson.integer(json, 'id'),
        name: GhJson.strOrNull(json, 'name'),
        avatarUrl: GhJson.strOrNull(json, 'avatar_url'),
        htmlUrl: GhJson.strOrNull(json, 'html_url'),
        bio: GhJson.strOrNull(json, 'bio'),
        company: GhJson.strOrNull(json, 'company'),
        location: GhJson.strOrNull(json, 'location'),
        blog: GhJson.strOrNull(json, 'blog'),
        twitterUsername: GhJson.strOrNull(json, 'twitter_username'),
        email: GhJson.strOrNull(json, 'email'),
        type: GhJson.str(json, 'type', fallback: 'User'),
        publicRepos: GhJson.integer(json, 'public_repos'),
        publicGists: GhJson.integer(json, 'public_gists'),
        followers: GhJson.integer(json, 'followers'),
        following: GhJson.integer(json, 'following'),
        createdAt: GhJson.date(json, 'created_at'),
        updatedAt: GhJson.date(json, 'updated_at'),
        hireable: GhJson.boolean(json, 'hireable'),
        siteAdmin: GhJson.boolean(json, 'site_admin'),
        raw: json,
      );

  /// 登录名。
  final String login;

  /// 数字 ID。
  final int id;

  /// 昵称。
  final String? name;

  /// 头像。
  final String? avatarUrl;

  /// 主页。
  final String? htmlUrl;

  /// 简介。
  final String? bio;

  /// 公司。
  final String? company;

  /// 位置。
  final String? location;

  /// 博客。
  final String? blog;

  /// Twitter 用户名。
  final String? twitterUsername;

  /// 邮箱（公开时才返回）。
  final String? email;

  /// 类型（`User` / `Organization` / `Bot`）。
  final String type;

  /// 公开仓库数。
  final int publicRepos;

  /// 公开 Gist 数。
  final int publicGists;

  /// 关注者数。
  final int followers;

  /// 正在关注数。
  final int following;

  /// 注册时间。
  final DateTime? createdAt;

  /// 资料更新时间。
  final DateTime? updatedAt;

  /// 是否在找工作。
  final bool hireable;

  /// 是否站点管理员。
  final bool siteAdmin;

  @override
  final Map<String, dynamic> raw;

  /// 是否组织。
  bool get isOrganization => type == 'Organization';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'login': login,
        'id': id,
        if (name != null) 'name': name,
        if (avatarUrl != null) 'avatarUrl': avatarUrl,
        if (htmlUrl != null) 'htmlUrl': htmlUrl,
        if (bio != null) 'bio': bio,
        if (company != null) 'company': company,
        if (location != null) 'location': location,
        if (blog != null) 'blog': blog,
        if (twitterUsername != null) 'twitterUsername': twitterUsername,
        if (email != null) 'email': email,
        'type': type,
        'publicRepos': publicRepos,
        'publicGists': publicGists,
        'followers': followers,
        'following': following,
        if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
        if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
        'hireable': hireable,
        'siteAdmin': siteAdmin,
      };

  @override
  String toString() => 'GhUserProfile($login)';
}

/// 组织资料（`GET /orgs/{org}`）。
class GhOrg extends GhRecord {
  /// 创建。
  const GhOrg({
    required this.login,
    required this.id,
    this.name,
    this.description,
    this.avatarUrl,
    this.htmlUrl,
    this.blog,
    this.location,
    this.email,
    this.twitterUsername,
    this.isVerified = false,
    this.publicRepos = 0,
    this.publicMembers = 0,
    this.followers = 0,
    this.following = 0,
    this.createdAt,
    this.updatedAt,
    this.raw = const <String, dynamic>{},
  });

  /// 由 JSON 构造。
  factory GhOrg.fromJson(Map<String, dynamic> json) => GhOrg(
        login: GhJson.str(json, 'login'),
        id: GhJson.integer(json, 'id'),
        name: GhJson.strOrNull(json, 'name'),
        description: GhJson.strOrNull(json, 'description'),
        avatarUrl: GhJson.strOrNull(json, 'avatar_url'),
        htmlUrl: GhJson.strOrNull(json, 'html_url'),
        blog: GhJson.strOrNull(json, 'blog'),
        location: GhJson.strOrNull(json, 'location'),
        email: GhJson.strOrNull(json, 'email'),
        twitterUsername: GhJson.strOrNull(json, 'twitter_username'),
        isVerified: GhJson.boolean(json, 'is_verified'),
        publicRepos: GhJson.integer(json, 'public_repos'),
        publicMembers: GhJson.integer(json, 'public_members'),
        followers: GhJson.integer(json, 'followers'),
        following: GhJson.integer(json, 'following'),
        createdAt: GhJson.date(json, 'created_at'),
        updatedAt: GhJson.date(json, 'updated_at'),
        raw: json,
      );

  /// 登录名（组织名）。
  final String login;

  /// 数字 ID。
  final int id;

  /// 显示名。
  final String? name;

  /// 描述。
  final String? description;

  /// 头像。
  final String? avatarUrl;

  /// 主页。
  final String? htmlUrl;

  /// 博客。
  final String? blog;

  /// 位置。
  final String? location;

  /// 邮箱。
  final String? email;

  /// Twitter 用户名。
  final String? twitterUsername;

  /// 是否已认证。
  final bool isVerified;

  /// 公开仓库数。
  final int publicRepos;

  /// 公开成员数。
  final int publicMembers;

  /// 关注者数。
  final int followers;

  /// 正在关注数。
  final int following;

  /// 创建时间。
  final DateTime? createdAt;

  /// 更新时间。
  final DateTime? updatedAt;

  @override
  final Map<String, dynamic> raw;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'login': login,
        'id': id,
        if (name != null) 'name': name,
        if (description != null) 'description': description,
        if (avatarUrl != null) 'avatarUrl': avatarUrl,
        if (htmlUrl != null) 'htmlUrl': htmlUrl,
        if (blog != null) 'blog': blog,
        if (location != null) 'location': location,
        if (email != null) 'email': email,
        if (twitterUsername != null) 'twitterUsername': twitterUsername,
        'isVerified': isVerified,
        'publicRepos': publicRepos,
        'publicMembers': publicMembers,
        'followers': followers,
        'following': following,
        if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
        if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
      };

  @override
  String toString() => 'GhOrg($login)';
}
