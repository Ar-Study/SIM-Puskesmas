import { describe, it } from 'node:test';
import assert from 'node:assert/strict';

import {
  formatQueueSpeechText,
  canTransitionQueueStatus,
  speakQueueCall,
  callQueueNumber,
  updateQueueStatus,
  getSoundPreference,
  setSoundPreference
} from '../src/lib/utils/queueService.js';

function createMockSupabase({
  queueRow = { id: 1, queue_number: 'A261225001', visit_id: 'VST-001', status: 'waiting' },
  visitRow = { visit_id: 'VST-001', call_times: 0 },
  queueError = null,
  visitSelectError = null,
  visitUpdateError = null
} = {}) {
  const operations = [];
  let currentQueue = { ...queueRow };
  let currentVisit = { ...visitRow };

  const client = {
    operations,
    getState: () => ({ queue: { ...currentQueue }, visit: { ...currentVisit } }),
    from(table) {
      if (table === 'queue_numbers') {
        return {
          update(payload) {
            return {
              eq(col, val) {
                operations.push({ table, action: 'update', payload, filter: { col, val } });
                if (!queueError && val === currentQueue[col]) {
                  currentQueue = { ...currentQueue, ...payload };
                }
                return {
                  select() {
                    return {
                      async single() {
                        if (queueError) return { data: null, error: queueError };
                        return { data: { ...currentQueue }, error: null };
                      }
                    };
                  }
                };
              }
            };
          }
        };
      }

      if (table === 'patient_visitations') {
        return {
          select(columns) {
            return {
              eq(col, val) {
                return {
                  async single() {
                    operations.push({ table, action: 'select', columns, filter: { col, val } });
                    if (visitSelectError) return { data: null, error: visitSelectError };
                    return { data: { ...currentVisit }, error: null };
                  }
                };
              }
            };
          },
          update(payload) {
            return {
              async eq(col, val) {
                operations.push({ table, action: 'update', payload, filter: { col, val } });
                if (visitUpdateError) return { data: null, error: visitUpdateError };
                if (val === currentVisit[col]) {
                  currentVisit = { ...currentVisit, ...payload };
                }
                return { data: { ...currentVisit }, error: null };
              }
            };
          }
        };
      }

      throw new Error(`Unexpected table: ${table}`);
    }
  };

  return client;
}

describe('formatQueueSpeechText', () => {
  it('spells out full queue number with patient name and clinic name', () => {
    const result = formatQueueSpeechText('A261225001', 'Budi Santoso', 'Poli Umum');
    assert.equal(
      result,
      'Nomor antrian A 2 6 1 2 2 5 0 0 1, atas nama Budi Santoso, silakan menuju ke Poli Umum'
    );
  });

  it('omits patient name clause when patientName is empty or null', () => {
    assert.equal(
      formatQueueSpeechText('A261225001', '', 'Poli Umum'),
      'Nomor antrian A 2 6 1 2 2 5 0 0 1, silakan menuju ke Poli Umum'
    );
    assert.equal(
      formatQueueSpeechText('A261225001', null, 'Poli Gigi'),
      'Nomor antrian A 2 6 1 2 2 5 0 0 1, silakan menuju ke Poli Gigi'
    );
    assert.equal(
      formatQueueSpeechText('A261225001', '   ', 'Poli KIA'),
      'Nomor antrian A 2 6 1 2 2 5 0 0 1, silakan menuju ke Poli KIA'
    );
  });

  it('falls back to "poli tujuan" when clinicName is missing or blank', () => {
    assert.equal(
      formatQueueSpeechText('B261225002', 'Siti Aminah', ''),
      'Nomor antrian B 2 6 1 2 2 5 0 0 2, atas nama Siti Aminah, silakan menuju ke poli tujuan'
    );
    assert.equal(
      formatQueueSpeechText('B261225002', null, null),
      'Nomor antrian B 2 6 1 2 2 5 0 0 2, silakan menuju ke poli tujuan'
    );
  });

  it('returns empty string when queueNumber is empty or missing', () => {
    assert.equal(formatQueueSpeechText('', 'Budi', 'Poli Umum'), '');
    assert.equal(formatQueueSpeechText(null, 'Budi', 'Poli Umum'), '');
  });
});

describe('canTransitionQueueStatus', () => {
  it('allows valid transitions including recall (called -> called)', () => {
    assert.equal(canTransitionQueueStatus('waiting', 'called'), true);
    assert.equal(canTransitionQueueStatus('waiting', 'cancelled'), true);
    assert.equal(canTransitionQueueStatus('called', 'called'), true);
    assert.equal(canTransitionQueueStatus('called', 'in_progress'), true);
    assert.equal(canTransitionQueueStatus('called', 'cancelled'), true);
    assert.equal(canTransitionQueueStatus('in_progress', 'completed'), true);
    assert.equal(canTransitionQueueStatus('in_progress', 'cancelled'), true);
    assert.equal(canTransitionQueueStatus('cancelled', 'waiting'), true);
  });

  it('rejects invalid transitions', () => {
    assert.equal(canTransitionQueueStatus('waiting', 'in_progress'), false);
    assert.equal(canTransitionQueueStatus('waiting', 'completed'), false);
    assert.equal(canTransitionQueueStatus('waiting', 'waiting'), false);
    assert.equal(canTransitionQueueStatus('called', 'waiting'), false);
    assert.equal(canTransitionQueueStatus('called', 'completed'), false);
    assert.equal(canTransitionQueueStatus('in_progress', 'waiting'), false);
    assert.equal(canTransitionQueueStatus('in_progress', 'called'), false);
    assert.equal(canTransitionQueueStatus('completed', 'waiting'), false);
    assert.equal(canTransitionQueueStatus('completed', 'called'), false);
    assert.equal(canTransitionQueueStatus('completed', 'in_progress'), false);
    assert.equal(canTransitionQueueStatus('completed', 'cancelled'), false);
    assert.equal(canTransitionQueueStatus('cancelled', 'called'), false);
    assert.equal(canTransitionQueueStatus('unknown', 'called'), false);
  });
});

describe('speakQueueCall', () => {
  it('calls cancel() and speak() with lang id-ID when enabled', () => {
    const events = [];
    const mockSpeech = {
      cancel() {
        events.push({ type: 'cancel' });
      },
      speak(utterance) {
        events.push({ type: 'speak', utterance });
      }
    };

    const spoken = speakQueueCall('Nomor antrian A 2 6 1 2 2 5 0 0 1', {
      enabled: true,
      speechSynthesis: mockSpeech
    });

    assert.equal(spoken, true);
    assert.equal(events.length, 2);
    assert.equal(events[0].type, 'cancel');
    assert.equal(events[1].type, 'speak');
    assert.equal(events[1].utterance.lang, 'id-ID');
    assert.equal(events[1].utterance.text, 'Nomor antrian A 2 6 1 2 2 5 0 0 1');
  });

  it('does nothing when enabled is false or speechSynthesis is undefined', () => {
    let called = false;
    const mockSpeech = {
      cancel() { called = true; },
      speak() { called = true; }
    };

    assert.equal(
      speakQueueCall('Nomor antrian A 2 6 1 2 2 5 0 0 1', {
        enabled: false,
        speechSynthesis: mockSpeech
      }),
      false
    );
    assert.equal(called, false);

    assert.equal(
      speakQueueCall('Nomor antrian A 2 6 1 2 2 5 0 0 1', {
        enabled: true,
        speechSynthesis: undefined
      }),
      false
    );

    assert.equal(
      speakQueueCall('', {
        enabled: true,
        speechSynthesis: mockSpeech
      }),
      false
    );
    assert.equal(called, false);
  });
});

describe('callQueueNumber', () => {
  it('updates queue_numbers (status: called, called_at) and increments patient_visitations.call_times', async () => {
    const mockSupabase = createMockSupabase({
      queueRow: { id: 12, queue_number: 'A261225001', visit_id: 'VST-100', status: 'waiting' },
      visitRow: { visit_id: 'VST-100', call_times: 1 }
    });

    const result = await callQueueNumber(mockSupabase, {
      id: 12,
      visit_id: 'VST-100',
      status: 'waiting'
    });

    const state = mockSupabase.getState();
    assert.equal(state.queue.status, 'called');
    assert.ok(state.queue.called_at, 'called_at should be set');
    assert.ok(!Number.isNaN(Date.parse(state.queue.called_at)), 'called_at should be valid ISO timestamp');
    assert.equal(state.visit.call_times, 2);
    assert.equal(result.queue.status, 'called');
    assert.equal(result.call_times, 2);
  });

  it('supports recall when status is already called and increments call_times again', async () => {
    const mockSupabase = createMockSupabase({
      queueRow: { id: 12, queue_number: 'A261225001', visit_id: 'VST-100', status: 'called' },
      visitRow: { visit_id: 'VST-100', call_times: 2 }
    });

    const result = await callQueueNumber(mockSupabase, {
      id: 12,
      visit_id: 'VST-100',
      status: 'called'
    });

    assert.equal(result.queue.status, 'called');
    assert.equal(result.call_times, 3);
  });

  it('rejects calling a completed or in_progress queue item', async () => {
    const mockSupabase = createMockSupabase({
      queueRow: { id: 12, visit_id: 'VST-100', status: 'completed' }
    });

    await assert.rejects(
      () => callQueueNumber(mockSupabase, { id: 12, visit_id: 'VST-100', status: 'completed' }),
      /tidak diizinkan|invalid/i
    );
  });
});

describe('updateQueueStatus', () => {
  it('transitions called -> in_progress without setting completed_at', async () => {
    const mockSupabase = createMockSupabase({
      queueRow: { id: 5, visit_id: 'VST-200', status: 'called', completed_at: null }
    });

    const updated = await updateQueueStatus(
      mockSupabase,
      { id: 5, visit_id: 'VST-200', status: 'called' },
      'in_progress'
    );

    assert.equal(updated.status, 'in_progress');
    assert.equal(updated.completed_at, null);
  });

  it('sets completed_at when transitioning in_progress -> completed', async () => {
    const mockSupabase = createMockSupabase({
      queueRow: { id: 5, visit_id: 'VST-200', status: 'in_progress', completed_at: null }
    });

    const updated = await updateQueueStatus(
      mockSupabase,
      { id: 5, visit_id: 'VST-200', status: 'in_progress' },
      'completed'
    );

    assert.equal(updated.status, 'completed');
    assert.ok(updated.completed_at, 'completed_at should be set');
    assert.ok(!Number.isNaN(Date.parse(updated.completed_at)));
  });

  it('transitions to cancelled from waiting/called/in_progress', async () => {
    const mockSupabase = createMockSupabase({
      queueRow: { id: 6, visit_id: 'VST-201', status: 'waiting' }
    });

    const updated = await updateQueueStatus(
      mockSupabase,
      { id: 6, visit_id: 'VST-201', status: 'waiting' },
      'cancelled'
    );

    assert.equal(updated.status, 'cancelled');
  });

  it('rejects invalid transitions', async () => {
    const mockSupabase = createMockSupabase({
      queueRow: { id: 7, visit_id: 'VST-202', status: 'waiting' }
    });

    await assert.rejects(
      () => updateQueueStatus(mockSupabase, { id: 7, status: 'waiting' }, 'completed'),
      /tidak diizinkan|invalid/i
    );
    assert.equal(mockSupabase.operations.length, 0);
  });
});

describe('sound preference helpers', () => {
  it('defaults to true when storage is unavailable or empty', () => {
    assert.equal(getSoundPreference(undefined), true);
    const emptyStorage = { getItem: () => null };
    assert.equal(getSoundPreference(emptyStorage), true);
  });

  it('reads and writes boolean values safely via storage', () => {
    const store = new Map();
    const mockStorage = {
      getItem: (k) => (store.has(k) ? store.get(k) : null),
      setItem: (k, v) => store.set(k, v)
    };

    assert.equal(getSoundPreference(mockStorage), true);
    assert.equal(setSoundPreference(false, mockStorage), false);
    assert.equal(getSoundPreference(mockStorage), false);
    assert.equal(setSoundPreference(true, mockStorage), true);
    assert.equal(getSoundPreference(mockStorage), true);
  });

  it('handles storage errors gracefully without throwing', () => {
    const brokenStorage = {
      getItem() { throw new Error('SecurityError'); },
      setItem() { throw new Error('QuotaExceededError'); }
    };

    assert.equal(getSoundPreference(brokenStorage), true);
    assert.equal(setSoundPreference(false, brokenStorage), false);
  });
});
