import 'package:flutter_test/flutter_test.dart';
import 'package:segue/ui/widgets/artwork.dart';

void main() {
  const dz =
      'https://cdn-images.dzcdn.net/images/cover/abc/1000x1000-000000-80-0-0.jpg';
  const ya = 'https://avatars.yandex.net/get-music-content/1/x.a.2-1/400x400';
  const ap =
      'https://is1-ssl.mzstatic.com/image/thumb/Music/v4/a/b.jpg/400x400cc.jpg';
  const yt = 'https://i.ytimg.com/vi/abc/hq720.jpg';

  test('Deezer: smaller for small rows, as is for the big player', () {
    expect(coverUrlFor(dz, 96), contains('/140x140-'));
    expect(coverUrlFor(dz, 900), dz);
  });

  test('Yandex and Apple: larger for the big player only', () {
    expect(coverUrlFor(ya, 96), ya);
    expect(coverUrlFor(ya, 900), endsWith('/1000x1000'));
    expect(coverUrlFor(ya, 500), endsWith('/600x600'));
    expect(coverUrlFor(ap, 900), endsWith('/1000x1000cc.jpg'));
  });

  test('YouTube: the small thumbnail for rows', () {
    expect(coverUrlFor(yt, 96), endsWith('/mqdefault.jpg'));
    expect(coverUrlFor(yt, 900), yt);
  });
}
