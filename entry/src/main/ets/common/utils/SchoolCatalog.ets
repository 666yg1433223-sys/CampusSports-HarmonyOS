/** Real school identities; bundled logo provenance is recorded in assets/school-logos/sources.md. */
export class SchoolCatalog {
  private static readonly SCHOOL_NAMES: Array<string> = [
    '南宁学院', '广西大学', '广西民族大学', '南宁师范大学', '广西医科大学', '桂林电子科技大学', '深圳大学'
  ];

  public static names(): Array<string> {
    return SchoolCatalog.SCHOOL_NAMES.slice();
  }

  public static logo(school: string): Resource | undefined {
    switch (school.trim()) {
      case '南宁学院': return $r('app.media.school_logo_nnxy');
      case '广西大学': return $r('app.media.school_logo_gxu');
      case '广西民族大学': return $r('app.media.school_logo_gxmzu');
      case '南宁师范大学': return $r('app.media.school_logo_nnnu');
      case '广西医科大学': return $r('app.media.school_logo_gxmu');
      case '桂林电子科技大学': return $r('app.media.school_logo_guet');
      case '深圳大学': return $r('app.media.school_logo_szu');
      default: return undefined;
    }
  }

  public static shortName(school: string): string {
    switch (school.trim()) {
      case '南宁学院': return '南院';
      case '广西大学': return '西大';
      case '广西民族大学': return '民大';
      case '南宁师范大学': return '南师';
      case '广西医科大学': return '医大';
      case '桂林电子科技大学': return '桂电';
      case '深圳大学': return '深大';
      default: return school.trim().slice(0, 2) || '学校';
    }
  }

  public static city(school: string): string {
    const normalized: string = school.trim();
    if (normalized === '桂林电子科技大学') {
      return '桂林';
    }
    if (normalized === '深圳大学') {
      return '深圳';
    }
    return SchoolCatalog.SCHOOL_NAMES.includes(normalized) ? '南宁' : '';
  }

  public static fromTeamName(teamName: string): string {
    const normalized: string = teamName.trim();
    return SchoolCatalog.SCHOOL_NAMES.find((school: string): boolean => normalized === school ||
      normalized.startsWith(school + '·') || normalized.startsWith(school + ' ') ||
      normalized.startsWith(school + '（') || normalized.startsWith(school + '(')) ?? '';
  }
}
