/** Original full-colour sport covers. Display without Image.fillColor or colorFilter. */
export class SportCoverTheme {
  public static cover(kind: string): Resource {
    switch (kind) {
      case 'basketball':
        return $r('app.media.sport_cover_basketball');
      case 'football':
        return $r('app.media.sport_cover_football');
      case 'badminton':
        return $r('app.media.sport_cover_badminton');
      case 'table_tennis':
        return $r('app.media.sport_cover_table_tennis');
      case 'volleyball':
        return $r('app.media.sport_cover_volleyball');
      case 'tennis':
        return $r('app.media.sport_cover_tennis');
      case 'running':
        return $r('app.media.sport_cover_running');
      case 'swimming':
        return $r('app.media.sport_cover_swimming');
      case 'skipping':
        return $r('app.media.sport_cover_skipping');
      default:
        return $r('app.media.sport_cover_general');
    }
  }
}
