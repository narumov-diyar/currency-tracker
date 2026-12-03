import exec from 'k6/execution';
import { call, checkedRead, password, prepareUsers, quick, resultFile, stats, userFor } from './common.js';
import { editAlert, editPair } from './mix.js';

// Интенсивность растёт ступенями, пока стенд не откажет: больше 1 % ошибок
// на ступени или k6 не может выдать заданную интенсивность, потому что все
// виртуальные пользователи ждут ответа.
const read = __ENV.LOAD_CASE === 'breakpoint-read';
const workload = read ? 'read' : 'mix';
const steps = {
  mix: quick ? [20, 80, 200] : [20, 40, 60, 80, 100, 120, 140, 160, 180, 200, 240, 280, 320, 400],
  read: quick ? [400, 1200] : [200, 400, 600, 800, 1000, 1200, 1400, 1600, 1800, 2000, 2500, 3000],
}[workload];
const endpoints = read ? ['watchlist', 'history'] : ['watchlist', 'history', 'login'];
const ramp = quick ? 2 : 5;
const hold = quick ? 6 : 30;
const maxVUs = 1000;

const name = (rate) => `step_${rate}`;
const thresholds = {};
for (const rate of steps) {
  const step = name(rate);
  thresholds[`load_errors{scenario:${step},phase:steady}`] =
    [{ threshold: 'rate<0.01', abortOnFail: true, delayAbortEval: '5s' }];
  thresholds[`dropped_iterations{scenario:${step}}`] =
    [{ threshold: `count<${Math.ceil(rate * (ramp + hold) * 0.01)}`, abortOnFail: true }];
  // Пороги ниже ничего не проверяют: они нужны, чтобы k6 вывел в итог
  // показатели каждой ступени отдельно.
  thresholds[`load_requests{scenario:${step},phase:steady}`] = ['count>=0'];
  for (const endpoint of endpoints) {
    thresholds[`load_latency{scenario:${step},endpoint:${endpoint},phase:steady}`] = ['p(95)>=0'];
  }
}

export const options = {
  setupTimeout: '8m',
  summaryTrendStats: stats,
  thresholds,
  scenarios: Object.fromEntries(steps.map((rate, index) => [name(rate), {
    executor: 'ramping-arrival-rate', startRate: steps[index - 1] ?? rate, timeUnit: '1s',
    startTime: `${index * (ramp + hold + 5)}s`, gracefulStop: '5s',
    preAllocatedVUs: Math.min(200, rate), maxVUs,
    stages: [{ target: rate, duration: `${ramp}s` }, { target: rate, duration: `${hold}s` }],
  }])),
};

export function setup() {
  const users = prepareUsers();
  console.log(`Ступени начинаются: ${new Date().toISOString()}`);
  return users;
}

export default function (users) {
  const phase = Date.now() - exec.scenario.startTime < ramp * 1000 ? 'ramp' : 'steady';
  const vu = exec.vu.idInTest;
  const user = userFor(users, vu);
  const pick = Math.random();
  if (read) {
    checkedRead(pick < 0.7 ? 'watchlist' : 'history', user, Math.random(), phase);
    return;
  }
  // Доли методов как в расчётной смеси. Правки делает только тот, у кого
  // пользователь свой: два VU одного пользователя добавляли бы одну и ту же
  // пару и получали бы 409.
  if (pick < 0.61) checkedRead('watchlist', user, Math.random(), phase);
  else if (pick < 0.86) checkedRead('history', user, Math.random(), phase);
  else if (pick < 0.98) call('POST', '/api/auth/login', { operation: 'login', phase, data: { email: user.email, password } });
  else if (vu > users.length) checkedRead('watchlist', user, Math.random(), phase);
  else if (pick < 0.99) editPair(user, phase);
  else editAlert(user, phase);
}

export const handleSummary = (data) => resultFile(`breakpoint-${workload}`, data);
