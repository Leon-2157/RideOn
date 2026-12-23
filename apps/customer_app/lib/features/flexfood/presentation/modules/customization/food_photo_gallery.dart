part of 'food_customization_sheet.dart';

class _FoodPhotoGallery extends StatefulWidget {
  final List<String> images;

  const _FoodPhotoGallery({required this.images});

  @override
  State<_FoodPhotoGallery> createState() => _FoodPhotoGalleryState();
}

class _FoodPhotoGalleryState extends State<_FoodPhotoGallery> {
  int _page = 0;

  Widget _thumbnail(int index) {
    final url = widget.images.isEmpty ? '' : widget.images[index];
    final image = RideOnNetworkImage(
      imageUrl: url,
      width: double.infinity,
      height: double.infinity,
      fallbackIcon: Icons.fastfood_rounded,
    );
    if (url.isEmpty) return image;
    return GestureDetector(
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) =>
              _FoodPhotoPreview(images: widget.images, initialPage: index),
        ),
      ),
      child: Semantics(
        button: true,
        label: 'Lihat foto menu ${index + 1}',
        child: image,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.images.length;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: count < 2
          ? SizedBox.square(dimension: 60, child: _thumbnail(0))
          : SizedBox(
              height: 154,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PageView.builder(
                    key: const ValueKey('menu_photo_gallery'),
                    itemCount: count,
                    onPageChanged: (page) => setState(() => _page = page),
                    itemBuilder: (_, index) => _thumbnail(index),
                  ),
                  Positioned(
                    bottom: 8,
                    right: 8,
                    child: _PhotoCounter(page: _page, count: count),
                  ),
                ],
              ),
            ),
    );
  }
}

class _FoodPhotoPreview extends StatefulWidget {
  final List<String> images;
  final int initialPage;

  const _FoodPhotoPreview({required this.images, required this.initialPage});

  @override
  State<_FoodPhotoPreview> createState() => _FoodPhotoPreviewState();
}

class _FoodPhotoPreviewState extends State<_FoodPhotoPreview> {
  late int _page = widget.initialPage;
  late final _controller = PageController(initialPage: widget.initialPage);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _movePage(int step) {
    final next = _page + step;
    if (next < 0 || next >= widget.images.length) return;
    _controller.animateToPage(
      next,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        leading: const CloseButton(),
      ),
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            PageView.builder(
              key: const ValueKey('menu_photo_preview'),
              controller: _controller,
              // InteractiveViewer owns the gestures. Only an unzoomed swipe
              // changes pages; zoomed drags pan the current photo instead.
              physics: const NeverScrollableScrollPhysics(),
              onPageChanged: (page) => setState(() => _page = page),
              itemCount: widget.images.length,
              itemBuilder: (_, index) => _ZoomableFoodPhoto(
                image: widget.images[index],
                onSwipe: _movePage,
              ),
            ),
            if (widget.images.length > 1)
              Positioned(
                bottom: 12,
                right: 12,
                child: _PhotoCounter(page: _page, count: widget.images.length),
              ),
          ],
        ),
      ),
    );
  }
}

class _ZoomableFoodPhoto extends StatefulWidget {
  final String image;
  final ValueChanged<int> onSwipe;

  const _ZoomableFoodPhoto({required this.image, required this.onSwipe});

  @override
  State<_ZoomableFoodPhoto> createState() => _ZoomableFoodPhotoState();
}

class _ZoomableFoodPhotoState extends State<_ZoomableFoodPhoto> {
  final _transform = TransformationController();
  bool _canSwipe = false;
  Offset _drag = Offset.zero;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return InteractiveViewer(
      transformationController: _transform,
      minScale: 1,
      maxScale: 4,
      onInteractionStart: (details) {
        _canSwipe =
            details.pointerCount == 1 &&
            _transform.value.getMaxScaleOnAxis() <= 1.001;
        _drag = Offset.zero;
      },
      onInteractionUpdate: (details) {
        if (details.pointerCount != 1) _canSwipe = false;
        _drag += details.focalPointDelta;
      },
      onInteractionEnd: (_) {
        if (_canSwipe &&
            _drag.dx.abs() >= 48 &&
            _drag.dx.abs() > _drag.dy.abs()) {
          widget.onSwipe(_drag.dx < 0 ? 1 : -1);
        }
      },
      child: RideOnNetworkImage(
        imageUrl: widget.image,
        width: double.infinity,
        height: double.infinity,
        fit: BoxFit.contain,
        fallbackIcon: Icons.fastfood_rounded,
      ),
    );
  }
}

class _PhotoCounter extends StatelessWidget {
  final int page;
  final int count;

  const _PhotoCounter({required this.page, required this.count});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: Text(
            '${page + 1}/$count',
            semanticsLabel: 'Foto ${page + 1} dari $count',
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
        ),
      ),
    );
  }
}
