import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class ImageErrorHandler {
  static Widget buildUserImage({
    required String? imageUrl,
    double size = 50,
    bool isDriver = false,
    BoxFit fit = BoxFit.cover,
    bool forceAppLogoForRider = false,
  }) {
    Widget defaultAvatar = _buildDefaultAvatar(size, isDriver);

    if (forceAppLogoForRider && !isDriver) {
      return defaultAvatar;
    }

    if (imageUrl == null || imageUrl.isEmpty || imageUrl == '') {
      return defaultAvatar;
    }

    return CachedNetworkImage(
      imageUrl: imageUrl,
      imageBuilder: (context, imageProvider) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          image: DecorationImage(
            image: imageProvider,
            fit: fit,
          ),
        ),
      ),
      placeholder: (context, url) => _buildLoadingIndicator(size),
      errorWidget: (context, url, error) {
        return defaultAvatar;
      },
      maxWidthDiskCache: (size * 2).toInt(),
      maxHeightDiskCache: (size * 2).toInt(),
      memCacheWidth: (size * 2).toInt(),
      memCacheHeight: (size * 2).toInt(),
    );
  }

  static Widget _buildDefaultAvatar(double size, bool isDriver) => Builder(builder: (context) {
    if (!isDriver) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            colors: [Colors.white, context.palette.surfaceVariant],
            begin: AlignmentDirectional.topEnd,
            end: AlignmentDirectional.bottomStart,
          ),
          border: Border.all(
            color: context.palette.border,
            width: 2.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 12,
              offset: const Offset(0, 4),
              spreadRadius: 1,
            ),
            BoxShadow(
              color: Colors.grey.withValues(alpha: 0.1),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipOval(
          child: Container(
            padding: EdgeInsets.all(size * 0.15),
            color: Colors.white,
            child: Image.asset(
              'assets/images/tt.png',
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) {
                return Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [Colors.purple.shade400, Colors.purple.shade700],
                    ),
                  ),
                  child: Icon(
                    Icons.person,
                    color: Colors.white,
                    size: size * 0.5,
                  ),
                );
              },
            ),
          ),
        ),
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [Colors.blue.shade400, Colors.blue.shade700],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Icon(
        Icons.directions_car,
        color: Colors.white,
        size: size * 0.5,
      ),
    );
  });

  static Widget _buildLoadingIndicator(double size) => Builder(builder: (context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: context.palette.border,
      ),
      child: Center(
        child: SizedBox(
          width: size * 0.4,
          height: size * 0.4,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(context.palette.textDisabled),
          ),
        ),
      ),
    );
  });

  static Widget buildImage({
    required String? imageUrl,
    required double width,
    required double height,
    BoxFit fit = BoxFit.cover,
    BorderRadius? borderRadius,
  }) {
    if (imageUrl == null || imageUrl.isEmpty) {
      return _buildImagePlaceholder(width, height, borderRadius);
    }

    return ClipRRect(
      borderRadius: borderRadius ?? BorderRadius.zero,
      child: CachedNetworkImage(
        imageUrl: imageUrl,
        width: width,
        height: height,
        fit: fit,
        placeholder: (context, url) =>
            _buildImagePlaceholder(width, height, null),
        errorWidget: (context, url, error) =>
            _buildImagePlaceholder(width, height, null),
      ),
    );
  }

  static Widget _buildImagePlaceholder(
    double width,
    double height,
    BorderRadius? borderRadius,
  ) => Builder(builder: (context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: context.palette.border,
        borderRadius: borderRadius,
      ),
      child: Icon(
        Icons.image_outlined,
        color: context.palette.textDisabled,
        size: width * 0.3,
      ),
    );
  });
}
