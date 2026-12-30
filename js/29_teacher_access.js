
'use strict';
function _taLang() {
  const lang = window.I18N?.current;
  return ['en','my','th','jp','zh','km','ms'].includes(lang) ? lang : 'en';
}

const _TA_UI = {
  en: {
    loading:'Loading…', manageTitle:'Manage Access', subtitle:'Set class, subject, and permission access for',
    classes:'Classes', subjects:'Subjects', permissions:'Permission Settings', permissionModes:'Default / Allow / Deny',
    selectClass:'Select class', selectSubject:'Select subject', add:'Add', closeButton:'Close',
    noClasses:'No class assignments yet.', noSubjects:'No subject assignments yet.',
    default:'Default', allowed:'Allow', denied:'Deny', defaultAllowed:'Allowed', defaultDenied:'Denied',
    allowedState:'Allowed', deniedState:'Denied', defaultState:'Default', notConfiguredState:'Not configured',
    permissionHelp:'Default permission follows the teacher role. For class/subject-specific access, select the relevant class and subject.',
    classRequired:'Please select a class first.', classSubjectRequired:'Please select a class and subject first.',
    saved:'Permission saved.', saveFailed:'Could not save permission.', classAddFailed:'Could not add class.',
    classRemoveFailed:'Could not remove class.', subjectAddFailed:'Could not add subject.',
    subjectRemoveFailed:'Could not remove subject.', loadFailed:'Could not load permission information.', saveRefreshFailed:'Permission was saved, but the latest state could not be reloaded. Reopen Manage Access to verify.', accessDenied:'You are not authorized to manage this teacher.', authRequired:'Your session has expired. Sign in again.', operationFailed:'The operation could not be completed. Please try again.'
  },
  my: {
    loading:'တင်နေသည်…', manageTitle:'လုပ်ပိုင်ခွင့် စီမံရန်', subtitle:'အတွက် အတန်း၊ ဘာသာရပ်နှင့် လုပ်ပိုင်ခွင့် သတ်မှတ်ချက်များ',
    classes:'အတန်းများ', subjects:'ဘာသာရပ်များ', permissions:'လုပ်ပိုင်ခွင့် သတ်မှတ်ချက်များ', permissionModes:'မူလ / ခွင့်ပြု / ပိတ်ပင်',
    selectClass:'အတန်းရွေးပါ', selectSubject:'ဘာသာရပ်ရွေးပါ', add:'ထည့်မည်', closeButton:'ပိတ်မည်',
    noClasses:'အတန်းတာဝန်ပေးထားခြင်း မရှိသေးပါ။', noSubjects:'ဘာသာရပ်တာဝန်ပေးထားခြင်း မရှိသေးပါ။',
    default:'မူလ', allowed:'ခွင့်ပြု', denied:'ပိတ်ပင်', defaultAllowed:'ခွင့်ပြု', defaultDenied:'ပိတ်ပင်',
    allowedState:'ခွင့်ပြုထား', deniedState:'ပိတ်ပင်ထား', defaultState:'မူလ', notConfiguredState:'မသတ်မှတ်ရသေး',
    permissionHelp:'မူလခွင့်ပြုချက်သည် ဆရာ/ဆရာမ၏ role အတိုင်းဖြစ်သည်။ အတန်း/ဘာသာရပ်အလိုက် ခွင့်ပြုချက်အတွက် သက်ဆိုင်ရာအတန်းနှင့် ဘာသာရပ်ကို ရွေးပါ။',
    classRequired:'အတန်းကို အရင်ရွေးပါ။', classSubjectRequired:'အတန်းနှင့် ဘာသာရပ်ကို အရင်ရွေးပါ။',
    saved:'လုပ်ပိုင်ခွင့် သိမ်းပြီးပါပြီ။', saveFailed:'လုပ်ပိုင်ခွင့် သိမ်း၍ မရပါ။', classAddFailed:'အတန်းထည့်၍ မရပါ။',
    classRemoveFailed:'အတန်းဖယ်၍ မရပါ။', subjectAddFailed:'ဘာသာရပ်ထည့်၍ မရပါ။',
    subjectRemoveFailed:'ဘာသာရပ်ဖယ်၍ မရပါ။', loadFailed:'လုပ်ပိုင်ခွင့် အချက်အလက် တင်မရပါ။', saveRefreshFailed:'လုပ်ပိုင်ခွင့်ကို သိမ်းပြီးပါပြီ၊ သို့သော် နောက်ဆုံးအခြေအနေကို ပြန်မဖတ်နိုင်ပါ။ Manage Access ကို ပြန်ဖွင့်ပြီး စစ်ဆေးပါ။', accessDenied:'ဤဆရာ/ဆရာမကို စီမံခန့်ခွဲရန် ခွင့်ပြုချက်မရှိပါ။', authRequired:'သင့် session သက်တမ်းကုန်သွားပါပြီ။ ပြန်လည်ဝင်ရောက်ပါ။', operationFailed:'လုပ်ဆောင်မှု မအောင်မြင်ပါ။ ထပ်မံကြိုးစားပါ။'
  },
  ms: {
    loading:'Memuat…', manageTitle:'Urus Akses', subtitle:'Tetapkan kelas, subjek dan akses kebenaran untuk',
    classes:'Kelas', subjects:'Subjek', permissions:'Tetapan Kebenaran', permissionModes:'Lalai / Benarkan / Tolak',
    selectClass:'Pilih kelas', selectSubject:'Pilih subjek', add:'Tambah', closeButton:'Tutup',
    noClasses:'Tiada tugasan kelas lagi.', noSubjects:'Tiada tugasan subjek lagi.',
    default:'Lalai', allowed:'Benarkan', denied:'Tolak', defaultAllowed:'Dibenarkan', defaultDenied:'Ditolak',
    allowedState:'Dibenarkan', deniedState:'Ditolak', defaultState:'Lalai', notConfiguredState:'Belum dikonfigurasi',
    permissionHelp:'Kebenaran lalai mengikut peranan guru. Untuk akses khusus kelas/subjek, pilih kelas dan subjek berkaitan.',
    classRequired:'Sila pilih kelas dahulu.', classSubjectRequired:'Sila pilih kelas dan subjek dahulu.',
    saved:'Kebenaran disimpan.', saveFailed:'Tidak dapat menyimpan kebenaran.', classAddFailed:'Tidak dapat menambah kelas.',
    classRemoveFailed:'Tidak dapat membuang kelas.', subjectAddFailed:'Tidak dapat menambah subjek.',
    subjectRemoveFailed:'Tidak dapat membuang subjek.', loadFailed:'Tidak dapat memuatkan maklumat kebenaran.', saveRefreshFailed:'Kebenaran telah disimpan, tetapi keadaan terkini tidak dapat dimuat semula. Buka semula Manage Access untuk mengesahkan.', accessDenied:'Anda tidak dibenarkan mengurus guru ini.', authRequired:'Sesi anda telah tamat. Sila log masuk semula.', operationFailed:'Operasi tidak dapat diselesaikan. Sila cuba lagi.'
  },
  zh: {
    loading:'加载中…', manageTitle:'管理访问权限', subtitle:'为教师设置班级、科目和权限访问',
    classes:'班级', subjects:'科目', permissions:'权限设置', permissionModes:'默认 / 允许 / 拒绝',
    selectClass:'选择班级', selectSubject:'选择科目', add:'添加', closeButton:'关闭',
    noClasses:'暂无班级分配。', noSubjects:'暂无科目分配。',
    default:'默认', allowed:'允许', denied:'拒绝', defaultAllowed:'已允许', defaultDenied:'已拒绝',
    allowedState:'允许', deniedState:'拒绝', defaultState:'默认', notConfiguredState:'未配置',
    permissionHelp:'默认权限遵循教师角色。若要设置班级或科目专属权限，请选择对应班级和科目。',
    classRequired:'请先选择班级。', classSubjectRequired:'请先选择班级和科目。',
    saved:'权限已保存。', saveFailed:'无法保存权限。', classAddFailed:'无法添加班级。',
    classRemoveFailed:'无法移除班级。', subjectAddFailed:'无法添加科目。',
    subjectRemoveFailed:'无法移除科目。', loadFailed:'无法加载权限信息。', saveRefreshFailed:'权限已保存，但无法重新加载最新状态。请重新打开“管理访问权限”进行确认。', accessDenied:'您无权管理此教师。', authRequired:'登录会话已过期，请重新登录。', operationFailed:'操作未能完成，请重试。'
  },
  th: {
    loading:'กำลังโหลด…', manageTitle:'จัดการสิทธิ์การเข้าถึง', subtitle:'กำหนดชั้นเรียน วิชา และสิทธิ์การเข้าถึงสำหรับ',
    classes:'ชั้นเรียน', subjects:'วิชา', permissions:'ตั้งค่าสิทธิ์', permissionModes:'ค่าเริ่มต้น / อนุญาต / ปฏิเสธ',
    selectClass:'เลือกชั้นเรียน', selectSubject:'เลือกวิชา', add:'เพิ่ม', closeButton:'ปิด',
    noClasses:'ยังไม่มีชั้นเรียนที่ได้รับมอบหมาย', noSubjects:'ยังไม่มีวิชาที่ได้รับมอบหมาย',
    default:'ค่าเริ่มต้น', allowed:'อนุญาต', denied:'ปฏิเสธ', defaultAllowed:'อนุญาต', defaultDenied:'ปฏิเสธ',
    permissionHelp:'สิทธิ์เริ่มต้นจะอิงตามบทบาทของครู สำหรับสิทธิ์เฉพาะชั้นเรียนหรือวิชา ให้เลือกชั้นเรียนและวิชาที่เกี่ยวข้อง',
    classRequired:'กรุณาเลือกชั้นเรียนก่อน', classSubjectRequired:'กรุณาเลือกชั้นเรียนและวิชาก่อน',
    saved:'บันทึกสิทธิ์แล้ว', saveFailed:'ไม่สามารถบันทึกสิทธิ์ได้', classAddFailed:'ไม่สามารถเพิ่มชั้นเรียนได้',
    classRemoveFailed:'ไม่สามารถลบชั้นเรียนได้', subjectAddFailed:'ไม่สามารถเพิ่มวิชาได้',
    subjectRemoveFailed:'ไม่สามารถลบวิชาได้', loadFailed:'ไม่สามารถโหลดข้อมูลสิทธิ์ได้', saveRefreshFailed:'บันทึกสิทธิ์แล้ว แต่ไม่สามารถโหลดสถานะล่าสุดได้ โปรดเปิดจัดการสิทธิ์อีกครั้งเพื่อตรวจสอบ', accessDenied:'คุณไม่มีสิทธิ์จัดการครูคนนี้', authRequired:'เซสชันหมดอายุแล้ว กรุณาเข้าสู่ระบบอีกครั้ง', operationFailed:'ไม่สามารถดำเนินการได้ กรุณาลองอีกครั้ง'
  },
  jp: {
    loading:'読み込み中…', manageTitle:'アクセス管理', subtitle:'クラス・科目・権限を設定：',
    classes:'クラス', subjects:'科目', permissions:'権限設定', permissionModes:'既定 / 許可 / 拒否',
    selectClass:'クラスを選択', selectSubject:'科目を選択', add:'追加', closeButton:'閉じる',
    noClasses:'割り当てられたクラスはありません。', noSubjects:'割り当てられた科目はありません。',
    default:'既定', allowed:'許可', denied:'拒否', defaultAllowed:'許可', defaultDenied:'拒否',
    permissionHelp:'既定の権限は教師のロールに従います。クラス・科目ごとの権限を設定する場合は対象を選択してください。',
    classRequired:'先にクラスを選択してください。', classSubjectRequired:'先にクラスと科目を選択してください。',
    saved:'権限を保存しました。', saveFailed:'権限を保存できませんでした。', classAddFailed:'クラスを追加できませんでした。',
    classRemoveFailed:'クラスを削除できませんでした。', subjectAddFailed:'科目を追加できませんでした。', loadFailed:'権限情報を読み込めませんでした。', saveRefreshFailed:'権限は保存されましたが、最新状態を再読み込みできませんでした。Manage Access を開き直して確認してください。', accessDenied:'この教師を管理する権限がありません。', authRequired:'セッションの有効期限が切れました。再ログインしてください。', operationFailed:'操作を完了できませんでした。もう一度お試しください。'
  },
  km: {
    loading:'កំពុងផ្ទុក…', manageTitle:'គ្រប់គ្រងសិទ្ធិចូលប្រើ', subtitle:'កំណត់ថ្នាក់ មុខវិជ្ជា និងសិទ្ធិចូលប្រើសម្រាប់',
    classes:'ថ្នាក់', subjects:'មុខវិជ្ជា', permissions:'ការកំណត់សិទ្ធិ', permissionModes:'លំនាំដើម / អនុញ្ញាត / បដិសេធ',
    selectClass:'ជ្រើសរើសថ្នាក់', selectSubject:'ជ្រើសរើសមុខវិជ្ជា', add:'បន្ថែម', closeButton:'បិទ',
    noClasses:'មិនទាន់មានថ្នាក់ដែលបានចាត់តាំងទេ។', noSubjects:'មិនទាន់មានមុខវិជ្ជាដែលបានចាត់តាំងទេ។',
    default:'លំនាំដើម', allowed:'អនុញ្ញាត', denied:'បដិសេធ', defaultAllowed:'បានអនុញ្ញាត', defaultDenied:'បានបដិសេធ',
    permissionHelp:'សិទ្ធិលំនាំដើមអនុវត្តតាមតួនាទីគ្រូ។ សម្រាប់សិទ្ធិតាមថ្នាក់ ឬមុខវិជ្ជា សូមជ្រើសរើសថ្នាក់ និងមុខវិជ្ជាដែលពាក់ព័ន្ធ។',
    classRequired:'សូមជ្រើសរើសថ្នាក់ជាមុនសិន។', classSubjectRequired:'សូមជ្រើសរើសថ្នាក់ និងមុខវិជ្ជាជាមុនសិន។',
    saved:'បានរក្សាទុកសិទ្ធិ។', saveFailed:'មិនអាចរក្សាទុកសិទ្ធិបានទេ។', classAddFailed:'មិនអាចបន្ថែមថ្នាក់បានទេ។',
    classRemoveFailed:'មិនអាចដកថ្នាក់បានទេ។', subjectAddFailed:'មិនអាចបន្ថែមមុខវិជ្ជាបានទេ။',
    subjectRemoveFailed:'មិនអាចដកមុខវិជ្ជាបានទេ។', loadFailed:'មិនអាចផ្ទុកព័ត៌មានសិទ្ធិបានទេ។', saveRefreshFailed:'បានរក្សាទុកសិទ្ធិ ប៉ុន្តែមិនអាចផ្ទុកស្ថានភាពថ្មីបំផុតឡើងវិញបានទេ។ សូមបើក Manage Access ម្តងទៀតដើម្បីផ្ទៀងផ្ទាត់។', accessDenied:'អ្នកមិនមានសិទ្ធិគ្រប់គ្រងគ្រូនេះទេ។', authRequired:'សម័យចូលប្រើបានផុតកំណត់។ សូមចូលម្តងទៀត។', operationFailed:'មិនអាចបញ្ចប់ប្រតិបត្តិការបានទេ។ សូមព្យាយាមម្តងទៀត។'
  }
};

function _taUi(key) {
  return (_TA_UI[_taLang()] || _TA_UI.en)[key] || _TA_UI.en[key] || key;
}
function _taErrorMessage(error, fallbackKey) {
  const raw = String(error?.message || error || '').trim().toLowerCase();
  if (/admin_required|permission_denied|not_authorized|forbidden|42501/.test(raw)) return _taUi('accessDenied');
  if (/auth_required|session_expired|invalid_session|unauthenticated|401/.test(raw)) return _taUi('authRequired');
  if (/^[a-z0-9_ -]{1,80}$/.test(raw) && /(_required|_denied|_failed|_error|not_found|invalid_|duplicate_|unauthorized|forbidden)/.test(raw)) {
    return _taUi(fallbackKey || 'operationFailed');
  }
  // Never leak raw RPC identifiers or database error codes into the UI.
  if (!raw || /\b(sqlstate|postgres|postgrest|rpc_|constraint|violates|duplicate key|permission denied for function)\b/.test(raw)) {
    return _taUi(fallbackKey || 'operationFailed');
  }
  return String(error?.message || error || _taUi(fallbackKey || 'operationFailed'));
}

function _taText(key) {
  const dict = {
    en:{'dashboard.view':'View Dashboard','students.view':'View Students','students.edit':'Edit Student Information','leave.view':'View Leave Requests','leave.approve':'Approve / Reject Leave Requests','attendance.view':'View Attendance','attendance.edit':'Edit Attendance','homework.view':'View Homework','homework.create':'Create Homework','homework.edit':'Edit Homework','homework.delete':'Delete Homework','assessment.view':'View Assessments','assessment.create':'Create Assessments','assessment.edit':'Edit Assessments','assessment.delete':'Delete Assessments','billing.view':'View Billing (Whole School)','billing.write':'Manage Billing (Whole School)','billing.class.view':'View Billing (Assigned Classes)','billing.class.write':'Manage Billing (Assigned Classes)','billing.fees.manage':'Manage School-wide Fee Catalog','teachers.view':'View Teachers','teachers.manage':'Manage Teachers','permissions.manage':'Manage Permissions'},
    my:{'dashboard.view':'Dashboard ကြည့်ရှုရန်','students.view':'ကျောင်းသားများ ကြည့်ရှုရန်','students.edit':'ကျောင်းသားအချက်အလက် ပြင်ဆင်ရန်','leave.view':'ခွင့်တောင်းစာ ကြည့်ရှုရန်','leave.approve':'ခွင့်တောင်းစာ အတည်ပြု/ပယ်ချရန်','attendance.view':'တက်ရောက်မှု ကြည့်ရှုရန်','attendance.edit':'တက်ရောက်မှု ပြင်ဆင်ရန်','homework.view':'အိမ်စာ ကြည့်ရှုရန်','homework.create':'အိမ်စာ ထည့်သွင်းရန်','homework.edit':'အိမ်စာ ပြင်ဆင်ရန်','homework.delete':'အိမ်စာ ဖျက်ရန်','assessment.view':'အကဲဖြတ်ချက် ကြည့်ရှုရန်','assessment.create':'အကဲဖြတ်ချက် ထည့်သွင်းရန်','assessment.edit':'အကဲဖြတ်ချက် ပြင်ဆင်ရန်','assessment.delete':'အကဲဖြတ်ချက် ဖျက်ရန်','billing.view':'ငွေစာရင်း (ကျောင်းတစ်ကျောင်းလုံး) ကြည့်ရှုရန်','billing.write':'ငွေစာရင်း (ကျောင်းတစ်ကျောင်းလုံး) စီမံရန်','billing.class.view':'ပိုင်ဆိုင်ခွင့်ရှိသောအတန်းများ၏ ငွေစာရင်း ကြည့်ရှုရန်','billing.class.write':'ပိုင်ဆိုင်ခွင့်ရှိသောအတန်းများ၏ ငွေစာရင်း စီမံရန်','billing.fees.manage':'ကျောင်းတစ်ကျောင်းလုံး Fee Catalog စီမံရန်','teachers.view':'ဆရာ/ဆရာမများ ကြည့်ရှုရန်','teachers.manage':'ဆရာ/ဆရာမများ စီမံရန်','permissions.manage':'လုပ်ပိုင်ခွင့်များ စီမံရန်'},
    ms:{'dashboard.view':'Lihat Dashboard','students.view':'Lihat Pelajar','students.edit':'Edit Maklumat Pelajar','leave.view':'Lihat Permohonan Cuti','leave.approve':'Lulus / Tolak Permohonan Cuti','attendance.view':'Lihat Kehadiran','attendance.edit':'Edit Kehadiran','homework.view':'Lihat Kerja Rumah','homework.create':'Cipta Kerja Rumah','homework.edit':'Edit Kerja Rumah','homework.delete':'Padam Kerja Rumah','assessment.view':'Lihat Penilaian','assessment.create':'Cipta Penilaian','assessment.edit':'Edit Penilaian','assessment.delete':'Padam Penilaian','billing.view':'Lihat Bil (Seluruh Sekolah)','billing.write':'Urus Bil (Seluruh Sekolah)','billing.class.view':'Lihat Bil (Kelas Dibenarkan)','billing.class.write':'Urus Bil (Kelas Dibenarkan)','teachers.view':'Lihat Guru','teachers.manage':'Urus Guru' ,'permissions.manage':'Urus Kebenaran'},

    th:{'dashboard.view':'ดูแดชบอร์ด','students.view':'ดูนักเรียน','students.edit':'แก้ไขข้อมูลนักเรียน','leave.view':'ดูคำขอลา','leave.approve':'อนุมัติ / ปฏิเสธคำขอลา','attendance.view':'ดูการเข้าเรียน','attendance.edit':'แก้ไขการเข้าเรียน','homework.view':'ดูการบ้าน','homework.create':'สร้างการบ้าน','homework.edit':'แก้ไขการบ้าน','homework.delete':'ลบการบ้าน','assessment.view':'ดูการประเมิน','assessment.create':'สร้างการประเมิน','assessment.edit':'แก้ไขการประเมิน','assessment.delete':'ลบการประเมิน','billing.view':'ดูการเรียกเก็บเงิน (ทั้งโรงเรียน)','billing.write':'จัดการการเรียกเก็บเงิน (ทั้งโรงเรียน)','billing.class.view':'ดูการเรียกเก็บเงิน (ชั้นเรียนที่ได้รับอนุญาต)','billing.class.write':'จัดการการเรียกเก็บเงิน (ชั้นเรียนที่ได้รับอนุญาต)','teachers.view':'ดูครู','teachers.manage':'จัดการครู','permissions.manage':'จัดการสิทธิ์'},
    jp:{'dashboard.view':'ダッシュボードを見る','students.view':'生徒を見る','students.edit':'生徒情報を編集','leave.view':'休暇申請を見る','leave.approve':'休暇申請を承認 / 却下','attendance.view':'出欠を見る','attendance.edit':'出欠を編集','homework.view':'宿題を見る','homework.create':'宿題を作成','homework.edit':'宿題を編集','homework.delete':'宿題を削除','assessment.view':'評価を見る','assessment.create':'評価を作成','assessment.edit':'評価を編集','assessment.delete':'評価を削除','billing.view':'請求を見る（学校全体）','billing.write':'請求を管理（学校全体）','billing.class.view':'請求を見る（許可されたクラス）','billing.class.write':'請求を管理（許可されたクラス）','teachers.view':'教師を見る','teachers.manage':'教師を管理','permissions.manage':'権限を管理'},

    zh:{'dashboard.view':'查看仪表板','students.view':'查看学生','students.edit':'编辑学生信息','leave.view':'查看请假申请','leave.approve':'批准 / 拒绝请假申请','attendance.view':'查看考勤','attendance.edit':'编辑考勤','homework.view':'查看作业','homework.create':'创建作业','homework.edit':'编辑作业','homework.delete':'删除作业','assessment.view':'查看评估','assessment.create':'创建评估','assessment.edit':'编辑评估','assessment.delete':'删除评估','billing.view':'查看账单（全校）','billing.write':'管理账单（全校）','billing.class.view':'查看账单（获授权班级）','billing.class.write':'管理账单（获授权班级）','teachers.view':'查看教师','teachers.manage':'管理教师','permissions.manage':'管理权限'},
    km:{'dashboard.view':'មើលផ្ទាំងគ្រប់គ្រង','students.view':'មើលសិស្ស','students.edit':'កែសម្រួលព័ត៌មានសិស្ស','leave.view':'មើលសំណើសុំច្បាប់ឈប់','leave.approve':'អនុម័ត / បដិសេធសំណើសុំច្បាប់ឈប់','attendance.view':'មើលវត្តមាន','attendance.edit':'កែសម្រួលវត្តមាន','homework.view':'មើលកិច្ចការផ្ទះ','homework.create':'បង្កើតកិច្ចការផ្ទះ','homework.edit':'កែសម្រួលកិច្ចការផ្ទះ','homework.delete':'លុបកិច្ចការផ្ទះ','assessment.view':'មើលការវាយតម្លៃ','assessment.create':'បង្កើតការវាយតម្លៃ','assessment.edit':'កែសម្រួលការវាយតម្លៃ','assessment.delete':'លុបការវាយតម្លៃ','billing.view':'មើលវិក្កយបត្រ (ទូទាំងសាលា)','billing.write':'គ្រប់គ្រងវិក្កយបត្រ (ទូទាំងសាលា)','billing.class.view':'មើលវិក្កយបត្រ (ថ្នាក់ដែលបានអនុញ្ញាត)','billing.class.write':'គ្រប់គ្រងវិក្កយបត្រ (ថ្នាក់ដែលបានអនុញ្ញាត)','teachers.view':'មើលគ្រូ','teachers.manage':'គ្រប់គ្រងគ្រូ','permissions.manage':'គ្រប់គ្រងសិទ្ធិ'},
  };
  return (dict[_taLang()]?.[key] || dict.en[key] || _taPermissionFallback(key));
}
function _taCategory(key) {
  const dict = {
    en:{dashboard:'Dashboard',students:'Students',leave:'Leave Requests',attendance:'Attendance',homework:'Homework',assessment:'Assessments',billing:'Billing',teachers:'Teachers',permissions:'Permissions'},
    my:{dashboard:'ပင်မစာမျက်နှာ',students:'ကျောင်းသားများ',leave:'ခွင့်တောင်းစာ',attendance:'တက်ရောက်မှု',homework:'အိမ်စာ',assessment:'အကဲဖြတ်ချက်',billing:'ငွေစာရင်း',teachers:'ဆရာ/ဆရာမများ',permissions:'လုပ်ပိုင်ခွင့်များ'},
    ms:{dashboard:'Papan Pemuka',students:'Pelajar',leave:'Permohonan Cuti',attendance:'Kehadiran',homework:'Kerja Rumah',assessment:'Penilaian',billing:'Bil',teachers:'Guru',permissions:'Kebenaran'},
    th:{dashboard:'แดชบอร์ด',students:'นักเรียน',leave:'คำขอลา',attendance:'การเข้าเรียน',homework:'การบ้าน',assessment:'การประเมิน',billing:'การเรียกเก็บเงิน',teachers:'ครู',permissions:'สิทธิ์'},
    jp:{dashboard:'ダッシュボード',students:'生徒',leave:'休暇申請',attendance:'出欠',homework:'宿題',assessment:'評価',billing:'請求',teachers:'教師',permissions:'権限'},
    km:{dashboard:'ផ្ទាំងគ្រប់គ្រង',students:'សិស្ស',leave:'សំណើសុំច្បាប់ឈប់',attendance:'វត្តមាន',homework:'កិច្ចការផ្ទះ',assessment:'ការវាយតម្លៃ',billing:'វិក្កយបត្រ',teachers:'គ្រូ',permissions:'សិទ្ធិ'},
    zh:{dashboard:'仪表板',students:'学生',leave:'请假申请',attendance:'考勤',homework:'作业',assessment:'评估',billing:'账单',teachers:'教师',permissions:'权限'}
  };
  return dict[_taLang()]?.[key] || dict.en[key] || _taPermissionFallback(key);
}
function _taPermissionFallback(key) {
  const raw = String(key || '').trim();
  if (!raw) return '';
  const words = {
    en: {dashboard:'Dashboard',view:'View',read:'Read',create:'Create',edit:'Edit',update:'Update',delete:'Delete',manage:'Manage',write:'Manage',approve:'Approve',reject:'Reject',students:'Students',student:'Student',teachers:'Teachers',teacher:'Teacher',permissions:'Permissions',permission:'Permission',attendance:'Attendance',homework:'Homework',assessment:'Assessments',billing:'Billing',class:'Class',classes:'Classes',subject:'Subject',subjects:'Subjects',leave:'Leave',requests:'Requests',report:'Reports',reports:'Reports',export:'Export',import:'Import',settings:'Settings',profile:'Profile',access:'Access',school:'School',whole:'Whole',assigned:'Assigned',fees:'Fees',catalog:'Catalog'},
    my: {dashboard:'ပင်မစာမျက်နှာ',view:'ကြည့်ရှုရန်',read:'ဖတ်ရှုရန်',create:'ဖန်တီးရန်',edit:'ပြင်ဆင်ရန်',update:'ပြင်ဆင်ရန်',delete:'ဖျက်ရန်',manage:'စီမံရန်',write:'စီမံရန်',approve:'အတည်ပြုရန်',reject:'ပယ်ချရန်',students:'ကျောင်းသားများ',student:'ကျောင်းသား',teachers:'ဆရာ/ဆရာမများ',teacher:'ဆရာ/ဆရာမ',permissions:'လုပ်ပိုင်ခွင့်များ',permission:'လုပ်ပိုင်ခွင့်',attendance:'တက်ရောက်မှု',homework:'အိမ်စာ',assessment:'အကဲဖြတ်ချက်',billing:'ငွေစာရင်း',class:'အတန်း',classes:'အတန်းများ',subject:'ဘာသာရပ်',subjects:'ဘာသာရပ်များ',leave:'ခွင့်',requests:'တောင်းဆိုချက်များ',report:'အစီရင်ခံစာ',reports:'အစီရင်ခံစာများ',export:'ထုတ်ယူရန်',import:'ထည့်သွင်းရန်',settings:'ဆက်တင်များ',profile:'ကိုယ်ရေးအချက်အလက်',access:'ဝင်ရောက်ခွင့်',school:'ကျောင်း',whole:'တစ်ကျောင်းလုံး',assigned:'တာဝန်ပေးထားသော',fees:'ကြေးများ',catalog:'စာရင်း'},
    th: {dashboard:'แดชบอร์ด',view:'ดู',read:'อ่าน',create:'สร้าง',edit:'แก้ไข',update:'อัปเดต',delete:'ลบ',manage:'จัดการ',write:'จัดการ',approve:'อนุมัติ',reject:'ปฏิเสธ',students:'นักเรียน',student:'นักเรียน',teachers:'ครู',teacher:'ครู',permissions:'สิทธิ์',permission:'สิทธิ์',attendance:'การเข้าเรียน',homework:'การบ้าน',assessment:'การประเมิน',billing:'การเรียกเก็บเงิน',class:'ชั้นเรียน',classes:'ชั้นเรียน',subject:'วิชา',subjects:'วิชา',leave:'การลา',requests:'คำขอ',report:'รายงาน',reports:'รายงาน',export:'ส่งออก',import:'นำเข้า',settings:'การตั้งค่า',profile:'โปรไฟล์',access:'การเข้าถึง',school:'โรงเรียน',whole:'ทั้ง',assigned:'ที่ได้รับมอบหมาย',fees:'ค่าธรรมเนียม',catalog:'รายการ'},
    jp: {dashboard:'ダッシュボード',view:'閲覧',read:'読み取り',create:'作成',edit:'編集',update:'更新',delete:'削除',manage:'管理',write:'管理',approve:'承認',reject:'却下',students:'生徒',student:'生徒',teachers:'教師',teacher:'教師',permissions:'権限',permission:'権限',attendance:'出欠',homework:'宿題',assessment:'評価',billing:'請求',class:'クラス',classes:'クラス',subject:'科目',subjects:'科目',leave:'休暇',requests:'申請',report:'レポート',reports:'レポート',export:'エクスポート',import:'インポート',settings:'設定',profile:'プロフィール',access:'アクセス',school:'学校',whole:'全体',assigned:'割り当て済み',fees:'料金',catalog:'一覧'},
    ms: {dashboard:'Papan Pemuka',view:'Lihat',read:'Baca',create:'Cipta',edit:'Edit',update:'Kemas Kini',delete:'Padam',manage:'Urus',write:'Urus',approve:'Luluskan',reject:'Tolak',students:'Pelajar',student:'Pelajar',teachers:'Guru',teacher:'Guru',permissions:'Kebenaran',permission:'Kebenaran',attendance:'Kehadiran',homework:'Kerja Rumah',assessment:'Penilaian',billing:'Bil',class:'Kelas',classes:'Kelas',subject:'Subjek',subjects:'Subjek',leave:'Cuti',requests:'Permohonan',report:'Laporan',reports:'Laporan',export:'Eksport',import:'Import',settings:'Tetapan',profile:'Profil',access:'Akses',school:'Sekolah',whole:'Seluruh',assigned:'Ditugaskan',fees:'Yuran',catalog:'Katalog'},
    km: {dashboard:'ផ្ទាំងគ្រប់គ្រង',view:'មើល',read:'អាន',create:'បង្កើត',edit:'កែសម្រួល',update:'ធ្វើបច្ចុប្បន្នភាព',delete:'លុប',manage:'គ្រប់គ្រង',write:'គ្រប់គ្រង',approve:'អនុម័ត',reject:'បដិសេធ',students:'សិស្ស',student:'សិស្ស',teachers:'គ្រូ',teacher:'គ្រូ',permissions:'សិទ្ធិ',permission:'សិទ្ធិ',attendance:'វត្តមាន',homework:'កិច្ចការផ្ទះ',assessment:'ការវាយតម្លៃ',billing:'វិក្កយបត្រ',class:'ថ្នាក់',classes:'ថ្នាក់',subject:'មុខវិជ្ជា',subjects:'មុខវិជ្ជា',leave:'ច្បាប់ឈប់',requests:'សំណើ',report:'របាយការណ៍',reports:'របាយការណ៍',export:'នាំចេញ',import:'នាំចូល',settings:'ការកំណត់',profile:'ប្រវត្តិរូប',access:'ការចូលប្រើ',school:'សាលា',whole:'ទាំងមូល',assigned:'បានចាត់តាំង',fees:'ថ្លៃសេវា',catalog:'បញ្ជី'},
    zh: {dashboard:'仪表板',view:'查看',read:'读取',create:'创建',edit:'编辑',update:'更新',delete:'删除',manage:'管理',write:'管理',approve:'批准',reject:'拒绝',students:'学生',student:'学生',teachers:'教师',teacher:'教师',permissions:'权限',permission:'权限',attendance:'考勤',homework:'作业',assessment:'评估',billing:'账单',class:'班级',classes:'班级',subject:'科目',subjects:'科目',leave:'请假',requests:'申请',report:'报告',reports:'报告',export:'导出',import:'导入',settings:'设置',profile:'资料',access:'访问',school:'学校',whole:'全校',assigned:'已分配',fees:'费用',catalog:'目录'}
  };
  // Domain terms used by the live permission catalog. Keep fallback labels localized
  // even when a permission is introduced server-side before a dedicated key is added.
  const catalogTerms = {
    en: {communication:'Communication',daily:'Daily Reports','daily report':'Daily Report',incident:'Incidents','report card':'Report Card',timetable:'Timetable',send:'Send'},
    my: {communication:'ဆက်သွယ်ရေး',daily:'နေ့စဉ်အစီရင်ခံစာများ','daily report':'နေ့စဉ်အစီရင်ခံစာ',incident:'ဖြစ်စဉ်များ','report card':'အစီရင်ခံစာကတ်',timetable:'အချိန်ဇယား',send:'ပို့ရန်'},
    th: {communication:'การสื่อสาร',daily:'รายงานประจำวัน','daily report':'รายงานประจำวัน',incident:'เหตุการณ์','report card':'รายงานผลการเรียน',timetable:'ตารางเรียน',send:'ส่ง'},
    jp: {communication:'コミュニケーション',daily:'日次レポート','daily report':'日次レポート',incident:'インシデント','report card':'成績表',timetable:'時間割',send:'送信'},
    ms: {communication:'Komunikasi',daily:'Laporan Harian','daily report':'Laporan Harian',incident:'Insiden','report card':'Kad Laporan',timetable:'Jadual Waktu',send:'Hantar'},
    km: {communication:'ការទំនាក់ទំនង',daily:'របាយការណ៍ប្រចាំថ្ងៃ','daily report':'របាយការណ៍ប្រចាំថ្ងៃ',incident:'ឧប្បត្តិហេតុ','report card':'ប័ណ្ណរបាយការណ៍',timetable:'តារាងពេលវេលា',send:'ផ្ញើ'},
    zh: {communication:'通信',daily:'每日报告','daily report':'每日报告',incident:'事件','report card':'成绩单',timetable:'课程表',send:'发送'}
  };
  Object.assign(words.en, catalogTerms.en);
  Object.assign(words[_taLang()] || {}, catalogTerms[_taLang()] || {});
  const language = _taLang();
  return raw.split('.').map(function(part) {
    const normalized = part.replace(/[_-]+/g, ' ').replace(/([a-z])([A-Z])/g, '$1 $2').trim();
    return (words[language] && words[language][normalized.toLowerCase()]) ||
      (words.en[normalized.toLowerCase()]) ||
      normalized.replace(/\b\w/g, function(c){ return c.toUpperCase(); });
  }).join(' · ');
}
function _taDescription(key, fallback) {
  const description = String(fallback || '').trim();
  const permissionKey = String(key || '').trim();
  const label = _taText(key).trim();
  const normalize = (value) => String(value || '').replace(/\s+/g, ' ').trim().toLocaleLowerCase();
  // A key or a description that merely repeats the translated title adds noise,
  // leaks internal permission identifiers, and creates duplicate labels in the UI.
  if (!description || normalize(description) === normalize(permissionKey) ||
      normalize(description) === normalize(label)) return '';
  return description;
}
function _taAssignmentTypeLabel(type) {
  const dict = {
    en:{class_teacher:'Class Teacher',assistant:'Assistant Teacher',subject_teacher:'Subject Teacher',other:'Other'},
    my:{class_teacher:'အတန်းပိုင်ဆရာ/ဆရာမ',assistant:'အကူဆရာ/ဆရာမ',subject_teacher:'ဘာသာရပ်ဆရာ/ဆရာမ',other:'အခြားတာဝန်'},
    ms:{class_teacher:'Guru Kelas',assistant:'Guru Pembantu',subject_teacher:'Guru Mata Pelajaran',other:'Lain-lain'},
    th:{class_teacher:'ครูประจำชั้น',assistant:'ครูผู้ช่วย',subject_teacher:'ครูประจำวิชา',other:'อื่นๆ'},
    jp:{class_teacher:'担任',assistant:'補助教員',subject_teacher:'教科担当',other:'その他'},
    km:{class_teacher:'គ្រូប្រចាំថ្នាក់',assistant:'ជំនួយការគ្រូ',subject_teacher:'គ្រូប្រចាំមុខវិជ្ជា',other:'ផ្សេងទៀត'},
    zh:{class_teacher:'班主任',assistant:'助理教师',subject_teacher:'科任教师',other:'其他'}
  };
  return dict[_taLang()]?.[type] || dict.en[type] || type;
}

async function _teacherAccessRpc(action, teacherId, extra) {
  // Manage Access is an administrative capability. Fail closed in the UI; the RPC remains authoritative.
  if (!window.APP?.is_admin) throw new Error('ADMIN_REQUIRED');
  const sess = getWebSession();
  if (!sess?.session_token) throw new Error('AUTH_REQUIRED');
  return _webRpc('rpc_manage_teacher_access', Object.assign({
    p_session_token: sess.session_token,
    p_action: action,
    p_teacher_id: teacherId
  }, extra || {}));
}

/* Full four-language helper dictionaries are defined above. */

let _taRenderGeneration = 0;

function _taStartOperation(root) {
  if (!root || root.dataset.busy === 'true') return null;
  root.dataset.busy = 'true';
  root.querySelectorAll('button, select').forEach(function(el) { el.disabled = true; });
  return function() {
    if (!root.isConnected) return;
    root.dataset.busy = 'false';
    root.querySelectorAll('button, select').forEach(function(el) { el.disabled = false; });
  };
}

function _taOpt(value, label, selected) {
  return '<option value="' + esc(value) + '"' + (String(value) === String(selected) ? ' selected' : '') + '>' + esc(label) + '</option>';
}

function _taScopeControls(p, catalog) {
  if (p.scope_type !== 'class' && p.scope_type !== 'subject' && p.scope_type !== 'class_subject') return '';
  let h = '<div class="teacher-access-scope-controls">';
  if (p.scope_type === 'class' || p.scope_type === 'class_subject') {
    h += '<select class="form-input teacher-access-class" aria-label="' + esc(_taUi('selectClass')) + '"><option value="">'
      + _taUi('selectClass') + '</option>'
      + (catalog.classes || []).map(function(x){ return _taOpt(x,x,''); }).join('') + '</select>';
  }
  if (p.scope_type === 'subject' || p.scope_type === 'class_subject') {
    h += '<select class="form-input teacher-access-subject" aria-label="' + esc(_taUi('selectSubject')) + '"><option value="">'
      + _taUi('selectSubject') + '</option>'
      + (catalog.subjects || []).map(function(x){ return _taOpt(x.id, x.subject_name + (x.subject_code ? ' · ' + x.subject_code : ''), ''); }).join('') + '</select>';
  }
  return h + '</div>';
}
function _taOverride(overrides, key, scope, cls, subject) {
  return (overrides || []).find(function(x) {
    return x.permission_key === key && x.scope_type === scope &&
      (scope === 'global' ||
       (scope === 'class' && x.class_name === cls) ||
       (scope === 'subject' && String(x.subject_id) === String(subject)) ||
       (scope === 'class_subject' && x.class_name === cls && String(x.subject_id) === String(subject)));
  });
}
function _taEffectiveAllowed(teacher, permission, roleDefault, overrides, classAssignments, subjectAssignments, cls, subject) {
  const scope = permission.scope_type;
  const override = _taOverride(overrides, permission.permission_key, scope, cls, subject);
  // Explicit teacher Allow/Deny is authoritative for the selected target.
  if (override) return !!override.allowed;
  // Keep the same admin bypass semantics as private.web_has_permission().
  if (teacher.role === 'admin' || teacher.role === 'super_admin') return true;
  // Student data is assignment-scoped for teacher-like roles even though the
  // catalog permission itself is global. This mirrors the server-side
  // student-scope guard used by rpc_get_students and student RPCs.
  if ((permission.permission_key === 'students.view' || permission.permission_key === 'students.edit') &&
      ['teacher','senior_teacher','assistant_teacher'].includes(teacher.role)) {
    if (!roleDefault) return false;
    return (classAssignments || []).some(function(a){ return a.is_active; });
  }
  if (!roleDefault) return false;
  if (scope === 'global') return true;
  if (scope === 'class') {
    return !!(cls && (classAssignments || []).some(function(a) {
      return a.is_active && a.class_name === cls;
    }));
  }
  if (scope === 'subject') {
    return !!(subject && (subjectAssignments || []).some(function(a) {
      return a.is_active && String(a.subject_id) === String(subject);
    }));
  }
  if (scope === 'class_subject') {
    const hasClass = !!(cls && (classAssignments || []).some(function(a) {
      return a.is_active && a.class_name === cls;
    }));
    const hasSubject = !!(cls && subject && (subjectAssignments || []).some(function(a) {
      return a.is_active && a.class_name === cls && String(a.subject_id) === String(subject);
    }));
    return hasClass && hasSubject;
  }
  return false;
}
function _taEffectiveLabel(allowed) {
  return allowed ? '✓ ' + _taUi('defaultAllowed') : '✕ ' + _taUi('defaultDenied');
}
function _taStateLabel(state) {
  if (state === 'allow') return '✓ ' + _taUi('allowedState');
  if (state === 'deny') return '✕ ' + _taUi('deniedState');
  if (state === 'default') return '— ' + _taUi('defaultState');
  return '• ' + _taUi('notConfiguredState');
}
function _taStateClass(state) {
  return 'teacher-access-state teacher-access-state-' + (state || 'not-configured');
}

async function _renderTeacherAccess() {
  const root = document.getElementById('teacherAccessRoot');
  if (!root) return false;
  const generation = ++_taRenderGeneration;
  const teacherId = root.dataset.teacherId;
  const hasRenderedContent = root.dataset.loaded === 'true';
  const selectedScopes = {};
  root.querySelectorAll('.teacher-access-perm-row').forEach(function(row) {
    selectedScopes[row.dataset.permission] = {
      className: row.querySelector('.teacher-access-class')?.value || '',
      subjectId: row.querySelector('.teacher-access-subject')?.value || ''
    };
  });
  root.setAttribute('aria-busy', 'true');
  if (!hasRenderedContent) {
    root.innerHTML = '<div class="teacher-access-skeleton" aria-busy="true"><div class="teacher-access-skeleton-row"></div><div class="teacher-access-skeleton-row"></div><div class="teacher-access-skeleton-row"></div><span class="teacher-access-skeleton-label">' + _taUi('loading') + '</span></div>';
  }

  try {
    const results = await Promise.all([
      _teacherAccessRpc('catalog', teacherId),
      _teacherAccessRpc('list', teacherId)
    ]);
    if (generation !== _taRenderGeneration || !root.isConnected || document.getElementById('teacherAccessRoot') !== root) return false;
    const catalog = results[0] || {};
    const data = results[1] || {};
    const teacher = data.teacher || {};
    const classAssignments = (data.classes || []).filter(function(x){ return x.is_active; });
    const subjectAssignments = (data.subjects || []).filter(function(x){ return x.is_active; });
    const overrides = data.permissions || [];
    const roleDefaults = catalog.role_permissions || [];

    let html = '<div class="teacher-access-head"><strong>' + esc(teacher.teacher_name || '') +
      '</strong><span>' + esc(teacher.teacher_id || teacherId) + ' · ' + esc(typeof _teacherRoleLabel === 'function' ? _teacherRoleLabel(teacher.role || 'teacher') : (teacher.role || 'teacher')) + '</span></div>';

    html += '<section class="teacher-access-section">' +
      '<div class="teacher-access-section-head"><strong>' + _taUi('classes') + '</strong><span>' + classAssignments.length + '</span></div>' +
      '<div class="teacher-access-add-row"><select id="taClass" class="form-input"><option value="">' + _taUi('selectClass') + '</option>' +
      (catalog.classes || []).map(function(x){ return _taOpt(x,x,''); }).join('') +
      '</select><button class="btn-primary teacher-access-small" onclick="teacherAccessAddClass()">' + _taUi('add') + '</button></div>' +
      '<div class="teacher-access-chips">' +
      (classAssignments.length ? classAssignments.map(function(a){
        return '<span class="teacher-access-chip">' + esc(a.class_name) + ' · ' + esc(_taAssignmentTypeLabel(a.assignment_type)) +
          '<button type="button" data-teacher-access-remove-class data-class-name="' + esc(a.class_name) + '" data-assignment-type="' + esc(a.assignment_type) + '">×</button></span>';
      }).join('') : '<span class="text-muted">' + _taUi('noClasses') + '</span>') +
      '</div></section>';

    html += '<section class="teacher-access-section">' +
      '<div class="teacher-access-section-head"><strong>' + _taUi('subjects') + '</strong><span>' + subjectAssignments.length + '</span></div>' +
      '<div class="teacher-access-add-grid"><select id="taSubjectClass" class="form-input"><option value="">' + _taUi('selectClass') + '</option>' +
      (catalog.classes || []).map(function(x){ return _taOpt(x,x,''); }).join('') +
      '</select><select id="taSubject" class="form-input"><option value="">' + _taUi('selectSubject') + '</option>' +
      (catalog.subjects || []).map(function(x){ return _taOpt(x.id, x.subject_name + (x.subject_code ? ' · ' + x.subject_code : ''), ''); }).join('') +
      '</select><button class="btn-primary teacher-access-small" onclick="teacherAccessAddSubject()">' + _taUi('add') + '</button></div>' +
      '<div class="teacher-access-list">' +
      (subjectAssignments.length ? subjectAssignments.map(function(a){
        const s = (catalog.subjects || []).find(function(x){ return String(x.id) === String(a.subject_id); });
        return '<div class="teacher-access-item"><span>' + esc(a.class_name) + ' · ' + esc(s ? s.subject_name : ('#' + a.subject_id)) +
          '</span><button type="button" class="icon-btn-mini" data-teacher-access-remove-subject data-class-name="' + esc(a.class_name) + '" data-subject-id="' + Number(a.subject_id) + '">×</button></div>';
      }).join('') : '<span class="text-muted">' + _taUi('noSubjects') + '</span>') +
      '</div></section>';

    const groups = {};
    (catalog.permissions || []).forEach(function(p){ (groups[p.category] ||= []).push(p); });
    html += '<section class="teacher-access-section"><div class="teacher-access-section-head"><strong>' + _taUi('permissions') + '</strong><span>' + _taUi('permissionModes') + '</span></div>' +
      '<p class="form-help">' + _taUi('permissionHelp') + '</p><div class="teacher-access-permissions">';

    Object.keys(groups).forEach(function(category) {
      html += '<div class="teacher-access-perm-group"><div class="teacher-access-perm-category">' + esc(_taCategory(category)) + '</div>';
      groups[category].forEach(function(p) {
        const roleDefault = (roleDefaults.find(function(x){ return x.role === teacher.role && x.permission_key === p.permission_key; }) || {}).allowed;
        const override = p.scope_type === 'global' ? _taOverride(overrides,p.permission_key,p.scope_type,null,null) : null;
        const state = override ? (override.allowed ? 'allow' : 'deny') : 'default';
        const initialAllowed = _taEffectiveAllowed(teacher, p, !!roleDefault, overrides, classAssignments, subjectAssignments, null, null);
        const targetHint = p.scope_type === 'global' ? _taEffectiveLabel(initialAllowed) : '—';
        html += '<div class="teacher-access-perm-row" data-permission="' + esc(p.permission_key) + '" data-scope="' + esc(p.scope_type) + '">' +
          '<div class="teacher-access-perm-copy"><strong>' + esc(_taText(p.permission_key)) + '</strong>' +
          (_taDescription(p.permission_key, p.description || '') ? '<small>' + esc(_taDescription(p.permission_key, p.description || '')) + '</small>' : '') +
          '</div>' + _taScopeControls(p,catalog) +
          '<span class="' + _taStateClass(state) + '" data-config-state>' + esc(_taStateLabel(state)) + '</span>' +
          '<span class="teacher-access-effective" data-effective-state>' + esc(targetHint) + '</span>' +
          '<select class="teacher-access-perm-state" aria-label="' + _taUi('permissions') + '"><option value="default"' + (state === 'default' ? ' selected' : '') +
          '>' + _taUi('default') + '</option><option value="allow"' + (state === 'allow' ? ' selected' : '') +
          '>' + _taUi('allowed') + '</option><option value="deny"' + (state === 'deny' ? ' selected' : '') + '>' + _taUi('denied') + '</option></select></div>';
      });
      html += '</div>';
    });
    html += '</div></section>';
    root.innerHTML = html;
    root.dataset.loaded = 'true';
    root.removeAttribute('aria-busy');

    // Bind removal actions after rendering instead of interpolating JSON strings
    // into double-quoted inline onclick attributes (which breaks HTML parsing).
    root.querySelectorAll('[data-teacher-access-remove-class]').forEach(function(button) {
      button.addEventListener('click', function() {
        teacherAccessRemoveClass(button.dataset.className, button.dataset.assignmentType);
      });
    });
    root.querySelectorAll('[data-teacher-access-remove-subject]').forEach(function(button) {
      button.addEventListener('click', function() {
        teacherAccessRemoveSubject(button.dataset.className, button.dataset.subjectId);
      });
    });

    if (root.dataset.busy === 'true') root.querySelectorAll('button, select').forEach(function(el) { el.disabled = true; });

    root.querySelectorAll('.teacher-access-perm-row').forEach(function(row) {
      const previous = selectedScopes[row.dataset.permission];
      if (!previous) return;
      const classSelect = row.querySelector('.teacher-access-class');
      const subjectSelect = row.querySelector('.teacher-access-subject');
      if (classSelect && Array.from(classSelect.options).some(function(o){ return o.value === previous.className; })) classSelect.value = previous.className;
      if (subjectSelect && Array.from(subjectSelect.options).some(function(o){ return o.value === previous.subjectId; })) subjectSelect.value = previous.subjectId;
    });

    root.querySelectorAll('.teacher-access-perm-state').forEach(function(select) {
      select.addEventListener('change', function(){ teacherAccessSavePermission(select); });
    });
    root.querySelectorAll('.teacher-access-perm-row').forEach(function(row) {
      const state = row.querySelector('.teacher-access-perm-state');
      const refresh = function() {
        const scope = row.dataset.scope;
        const cls = row.querySelector('.teacher-access-class')?.value || null;
        const raw = row.querySelector('.teacher-access-subject')?.value || null;
        const subject = raw ? Number(raw) : null;
        const permission = (catalog.permissions || []).find(function(x){ return x.permission_key === row.dataset.permission; });
        const roleDefault = (roleDefaults.find(function(x){ return x.role === teacher.role && x.permission_key === row.dataset.permission; }) || {}).allowed;
        const override = _taOverride(overrides, row.dataset.permission, scope, cls, subject);
        const nextState = override ? (override.allowed ? 'allow' : 'deny') : 'default';
        state.value = nextState;
        const configState = row.querySelector('[data-config-state]');
        const targetReady = scope === 'global' || (scope === 'class' && !!cls) || (scope === 'subject' && !!subject) || (scope === 'class_subject' && !!cls && !!subject);
        const displayState = targetReady ? nextState : 'not-configured';
        if (configState) {
          configState.className = _taStateClass(displayState);
          configState.textContent = _taStateLabel(displayState);
        }
        const effective = row.querySelector('[data-effective-state]');
        if (effective) {
          effective.textContent = targetReady
            ? _taEffectiveLabel(_taEffectiveAllowed(teacher, permission || {permission_key: row.dataset.permission, scope_type: scope}, !!roleDefault, overrides, classAssignments, subjectAssignments, cls, subject))
            : '—';
        }
      };
      row.querySelectorAll('.teacher-access-class, .teacher-access-subject').forEach(function(sel) {
        sel.addEventListener('change', refresh);
      });
      refresh();
    });
    return true;
  } catch (e) {
    if (generation !== _taRenderGeneration || !root.isConnected || document.getElementById('teacherAccessRoot') !== root) return false;
    root.removeAttribute('aria-busy');
    const message = _taErrorMessage(e, 'loadFailed');
    if (hasRenderedContent) {
      const previousError = root.querySelector('.teacher-access-refresh-error');
      if (previousError) previousError.remove();
      const error = document.createElement('div');
      error.className = 'form-error teacher-access-refresh-error';
      error.textContent = message;
      root.prepend(error);
    } else {
      root.innerHTML = '<div class="form-error">' + message + '</div>';
    }
    return false;
  }
}

window.openTeacherAccess = async function(teacherId, teacherName) {
  if (!window.APP?.is_admin) {
    showToast(_taUi('accessDenied'));
    return;
  }

  /*
   * Do not paint the generic modal loading sheet.  The generic modal starts
   * with its own full-width/bottom-sheet animation, so showing "Loading…"
   * first makes Manage Access visibly flash as a horizontal card before the
   * real content replaces it.  Keep the shell hidden while the data loads,
   * then reveal the already-sized final sheet in one paint.
   */
  openModal('<div class="modal-sheet teacher-access-sheet teacher-modal-preparing" onclick="event.stopPropagation()" style="visibility:hidden">' +
    '<div class="modal-handle"></div><h3 class="modal-title">' + _taUi('manageTitle') + '</h3>' +
    '<p class="modal-subtitle">' + esc(teacherName) + ' ' + _taUi('subtitle') + '</p>' +
    '<div id="teacherAccessRoot" data-teacher-id="' + esc(teacherId) + '"></div>' +
    '<button class="btn-secondary mt16" onclick="closeModal()">' + _taUi('closeButton') + '</button></div>');
  try {
    await _renderTeacherAccess();
  } finally {
    const sheet = document.querySelector('.teacher-access-sheet');
    if (sheet) {
      sheet.classList.remove('teacher-modal-preparing');
      sheet.classList.add('teacher-modal-ready');
      sheet.style.visibility = 'visible';
    }
  }
};

window.teacherAccessAddClass = async function() {
  const root = document.getElementById('teacherAccessRoot');
  const value = document.getElementById('taClass')?.value;
  if (!value) return showToast(_taUi('classRequired'));
  const release = _taStartOperation(root);
  if (!release) return;
  try {
    await _teacherAccessRpc('class_add', root.dataset.teacherId, {p_class_name:value,p_assignment_type:'class_teacher'});
    await _renderTeacherAccess();
  } catch(e) { showToast(_taErrorMessage(e, 'classAddFailed')); }
  finally { release(); }
};

window.teacherAccessRemoveClass = async function(className, assignmentType) {
  const root = document.getElementById('teacherAccessRoot');
  const release = _taStartOperation(root);
  if (!release) return;
  try {
    await _teacherAccessRpc('class_remove', root.dataset.teacherId, {p_class_name:className,p_assignment_type:assignmentType});
    await _renderTeacherAccess();
  } catch(e) { showToast(_taErrorMessage(e, 'classRemoveFailed')); }
  finally { release(); }
};

window.teacherAccessAddSubject = async function() {
  const root = document.getElementById('teacherAccessRoot');
  const cls = document.getElementById('taSubjectClass')?.value;
  const subject = Number(document.getElementById('taSubject')?.value);
  if (!cls || !subject) return showToast(_taUi('classSubjectRequired'));
  const release = _taStartOperation(root);
  if (!release) return;
  try {
    await _teacherAccessRpc('subject_add', root.dataset.teacherId, {p_class_name:cls,p_subject_id:subject});
    await _renderTeacherAccess();
  } catch(e) { showToast(_taErrorMessage(e, 'subjectAddFailed')); }
  finally { release(); }
};

window.teacherAccessRemoveSubject = async function(className, subjectId) {
  const root = document.getElementById('teacherAccessRoot');
  const release = _taStartOperation(root);
  if (!release) return;
  try {
    await _teacherAccessRpc('subject_remove', root.dataset.teacherId, {p_class_name:className,p_subject_id:Number(subjectId)});
    await _renderTeacherAccess();
  } catch(e) { showToast(_taErrorMessage(e, 'subjectRemoveFailed')); }
  finally { release(); }
};

window.teacherAccessSavePermission = async function(select) {
  const root = document.getElementById('teacherAccessRoot');
  const row = select.closest('.teacher-access-perm-row');
  if (!root || !row) return;
  const key = row.dataset.permission;
  const scope = row.dataset.scope;
  const cls = row.querySelector('.teacher-access-class')?.value || null;
  const subjectRaw = row.querySelector('.teacher-access-subject')?.value || null;
  const subject = subjectRaw ? Number(subjectRaw) : null;
  if ((scope === 'class' || scope === 'class_subject') && !cls) { showToast(_taUi('classRequired')); select.value='default'; return; }
  if ((scope === 'subject' || scope === 'class_subject') && !subject) { showToast(_taUi('classSubjectRequired')); select.value='default'; return; }
  const release = _taStartOperation(root);
  if (!release) return;
  try {
    if (select.value === 'default') {
      await _teacherAccessRpc('permission_remove', root.dataset.teacherId, {p_permission_key:key,p_scope_type:scope,p_class_name:cls,p_subject_id:subject});
    } else {
      await _teacherAccessRpc('permission_set', root.dataset.teacherId, {p_permission_key:key,p_allowed:select.value === 'allow',p_scope_type:scope,p_class_name:cls,p_subject_id:subject});
    }
    const refreshed = await _renderTeacherAccess();
    showToast(refreshed ? _taUi('saved') : _taUi('saveRefreshFailed'));
  } catch(e) {
    await _renderTeacherAccess();
    showToast(_taErrorMessage(e, 'saveFailed'));
  } finally { release(); }
};
