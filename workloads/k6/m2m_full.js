import http from 'k6/http';
import { sleep } from 'k6';
import { check } from 'k6';

// This k6 scenario simulates a complete RSP transaction: starting a
// provisioning session, downloading the profile and activating it.
// The target base URL for the eUICC service can be overridden by
// setting the ``EUICC_URL`` environment variable when running k6.

const EUICC_URL = __ENV.EUICC_URL || 'http://localhost:8003';

export const options = {
  vus: 1,
  iterations: 1,
};

export default function () {
  // Phase 1: start a session (ES3)
  let startPayload = JSON.stringify({ use_pfs: false });
  let res = http.post(`${EUICC_URL}/session/start`, startPayload, { headers: { 'Content-Type': 'application/json' } });
  check(res, { 'start session status 200': (r) => r.status === 200 });
  let body = res.json();
  let sessionId = body.session_id;

  // Phase 2: download profile (ES8)
  let dlPayload = JSON.stringify({ session_id: sessionId });
  let res2 = http.post(`${EUICC_URL}/profile/download`, dlPayload, { headers: { 'Content-Type': 'application/json' } });
  check(res2, { 'download status 200': (r) => r.status === 200 });

  // Phase 3: activate profile
  let actPayload = JSON.stringify({ session_id: sessionId, profile_id: 'default' });
  let res3 = http.post(`${EUICC_URL}/profile/activate`, actPayload, { headers: { 'Content-Type': 'application/json' } });
  check(res3, { 'activate status 200': (r) => r.status === 200 });
  sleep(1);
}