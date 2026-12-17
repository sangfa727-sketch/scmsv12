/** SCMS v12 — 02G_api_admissions.js */
'use strict';
var API = window.API || {};
Object.assign(API, {
  async getAdmissions(filters = {}) {
      const res = await _webRpc('rpc_get_admissions', {
        p_session_token: _webSessionToken(),
        p_status: filters.status || null, p_class: filters.class || null,
      });
      return await API.signAdmissionPhotoUrls(res.rows || []);
    },
  
  async getAdmissionDetail(id) {
      const res = await _webRpc('rpc_get_admission_detail', { p_session_token: _webSessionToken(), p_id: id });
      if (res?.admission) {
        const [admission] = await API.signAdmissionPhotoUrls([res.admission]);
        res.admission = admission;
      }
      return res;
    },

  // Replace long-lived public object URLs with short-lived URLs. If signing
  // fails, preserve admission records but fail closed for the image itself.
  async signAdmissionPhotoUrls(rows) {
      if (!Array.isArray(rows) || !rows.length) return rows || [];
      const output = rows.map(row => ({ ...row }));
      const photoRows = output.filter(row => row?.id != null && row?.applicant_photo_available);
      if (!photoRows.length) return output;
      const sessionToken = _webSessionToken();
      if (!sessionToken) {
        photoRows.forEach(row => { row.applicant_photo_url = null; });
        return output;
      }
      for (let offset = 0; offset < photoRows.length; offset += 100) {
        const batch = photoRows.slice(offset, offset + 100);
        try {
          const resp = await fetch(
            `${SCMS_CONFIG.SUPABASE_URL}/functions/v1/admission-photo-signed-urls`,
            {
              method: 'POST',
              headers: {
                'apikey': SCMS_CONFIG.SUPABASE_ANON,
                'Authorization': 'Bearer ' + SCMS_CONFIG.SUPABASE_ANON,
                'Content-Type': 'application/json',
              },
              body: JSON.stringify({
                session_token: sessionToken,
                admission_ids: batch.map(row => String(row.id)),
              }),
            }
          );
          const result = await resp.json().catch(() => ({}));
          // Never fall back to the stored public object URL. A missing endpoint
          // is a deployment-order failure and must fail closed for the image;
          // keep the admission record usable while withholding the photo.
          // The private-bucket rollout remains blocked until this function is
          // deployed and verified end-to-end.
          const endpointMissing = resp.status === 404 &&
            /function not found|function does not exist/i.test(
              String(result?.message || result?.error || result?.code || '')
            );
          if (endpointMissing) {
            batch.forEach(row => { row.applicant_photo_url = null; });
            continue;
          }
          if (!resp.ok || !result?.ok || !result.photos || typeof result.photos !== 'object') {
            batch.forEach(row => { row.applicant_photo_url = null; });
            continue;
          }
          batch.forEach(row => {
            row.applicant_photo_url = result.photos[String(row.id)] || null;
          });
        } catch (_) {
          batch.forEach(row => { row.applicant_photo_url = null; });
        }
      }
      return output;
    },
  
  async createAdmission(data) {
      return _webRpc('rpc_create_admission', {
        p_session_token: _webSessionToken(),
        p_applicant_name_en: data.applicant_name_en, p_applicant_name_local: data.applicant_name_local || null,
        p_date_of_birth: data.date_of_birth || null, p_gender: data.gender || null,
        p_desired_class: data.desired_class || null, p_parent_name: data.parent_name || null,
        p_parent_phone: data.parent_phone || null, p_parent_email: data.parent_email || null,
        p_application_date: data.application_date || null, p_source: data.source || null,
        p_notes: data.notes || null,
      });
    },
  
  async updateAdmission(id, data) {
      return _webRpc('rpc_update_admission', {
        p_session_token: _webSessionToken(),
        p_id: id,
        p_applicant_name_en: data.applicant_name_en || null, p_applicant_name_local: data.applicant_name_local || null,
        p_date_of_birth: data.date_of_birth || null, p_gender: data.gender || null,
        p_desired_class: data.desired_class || null, p_parent_name: data.parent_name || null,
        p_parent_phone: data.parent_phone || null, p_parent_email: data.parent_email || null,
        p_source: data.source || null, p_notes: data.notes || null,
      });
    },
  
  async updateAdmissionStatus(id, status, extra = {}) {
      return _webRpc('rpc_update_admission_status', {
        p_session_token: _webSessionToken(),
        p_id: id, p_status: status,
        p_interview_date: extra.interview_date || null, p_notes: extra.notes || null,
      });
    },
  
  async deleteAdmission(id) {
      return _webRpc('rpc_delete_admission', { p_session_token: _webSessionToken(), p_id: id });
    },
  
  async convertAdmissionToStudent(id, data = {}) {
      return _webRpc('rpc_convert_admission_to_student', {
        p_session_token: _webSessionToken(),
        p_id: id, p_class: data.class || null, p_home_color: data.home_color || null,
        p_status: data.status || 'Pending',
      });
    },
  
  async uploadAdmissionPhoto(admissionId, file) {
      const blob = await _prepStudentPhoto(file);
      const form = new FormData();
      form.append('session_token', _webSessionToken());
      form.append('kind', 'admission');
      form.append('admission_id', String(admissionId));
      form.append('file', blob, 'applicant-photo.jpg');
      const resp = await fetch(
        `${SCMS_CONFIG.SUPABASE_URL}/functions/v1/upload-school-asset`,
        {
          method: 'POST',
          headers: {
            'apikey': SCMS_CONFIG.SUPABASE_ANON,
            'Authorization': 'Bearer ' + SCMS_CONFIG.SUPABASE_ANON,
          },
          body: form,
        }
      );
      const result = await resp.json().catch(() => ({}));
      if (!resp.ok || !result.ok || typeof result.url !== 'string') {
        throw new Error(result.error || `Photo upload failed (${resp.status})`);
      }
      return result.url;
    },
  
  async setAdmissionPhoto(id, photoUrl) {
      return _webRpc('rpc_set_admission_photo', {
        p_session_token: _webSessionToken(),
        p_id: id, p_photo_url: photoUrl,
      });
    },
  
  async linkAdmissionInvoice(id, invoiceId) {
      return _webRpc('rpc_link_admission_invoice', {
        p_session_token: _webSessionToken(),
        p_id: id, p_invoice_id: invoiceId,
      });
    },
  
  async activateStudent(studentId) {
      return _webRpc('rpc_activate_student', {
        p_session_token: _webSessionToken(),
        p_student_id: studentId,
      });
    },
});
window.API = API;
