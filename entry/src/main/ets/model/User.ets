/**
 * 用户实体：学生与管理员共用一张用户表。
 */
export class User {
  /** 学生角色标识 */
  public static readonly ROLE_STUDENT: string = 'student';
  /** 教师角色标识（权限预留，登录后暂按学生端展示） */
  public static readonly ROLE_TEACHER: string = 'teacher';
  /** 管理员角色标识 */
  public static readonly ROLE_ADMIN: string = 'admin';

  /** 主键 */
  public id: number = 0;
  /** 账号：学生为学号，管理员为手机号/自定义账号 */
  public account: string = '';
  /** 密码（SHA-256 加盐哈希，不存明文） */
  public password: string = '';
  /** 姓名 */
  public name: string = '';
  /** 学院 */
  public college: string = '';
  /** 学校（默认南宁学院） */
  public school: string = '南宁学院';
  /** 角色：student / teacher / admin */
  public role: string = User.ROLE_STUDENT;
  /** 班级 */
  public className: string = '';
  /** 年级专业 */
  public gradeMajor: string = '';
  /** 是否启用（禁用后无法登录） */
  public enabled: boolean = true;
}
