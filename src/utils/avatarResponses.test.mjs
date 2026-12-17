// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  readConversationList,
  readTranscript,
  recordingFilename,
  recordingType,
  nextReplyToSpeak,
  toolOutcome,
  addReply,
  readAgentRunIds,
} from './avatarResponses.ts'

test('reads the conversation array the list endpoint returns', () => {
  const body = { data: [{ id: 'c1', title: 'Launch plan', updated_at: '2026-12-08T10:00:00Z' }] }
  assert.deepEqual(readConversationList(body), body.data)
  assert.deepEqual(readConversationList({ data: [] }), [])
})

test('a malformed list is an error, not an empty History', () => {
  assert.throws(() => readConversationList({ data: { conversations: [] } }))
  assert.throws(() => readConversationList(null))
})

test('unwraps the transcript from the data envelope', () => {
  assert.equal(readTranscript({ data: { text: ' Draft a post ', language: 'en' } }), 'Draft a post')
  assert.equal(readTranscript({ data: { text: '   ' } }), '')
  assert.equal(readTranscript({ text: 'top level is not the contract' }), '')
})

test('names the upload after the format actually recorded', () => {
  assert.equal(recordingFilename('audio/webm;codecs=opus'), 'recording.webm')
  assert.equal(recordingFilename('audio/mp4'), 'recording.mp4')
  assert.equal(recordingType('audio/mp4;codecs=mp4a.40.2'), 'audio/mp4')
  assert.equal(recordingFilename(''), 'recording.webm')
})

test('speaks each assistant reply once, by message ID', () => {
  const messages = [
    { id: 'u1', role: 'user', content: 'Hi' },
    { id: 'a1', role: 'assistant', content: 'Hello' },
  ]
  assert.equal(nextReplyToSpeak(messages, null)?.id, 'a1')
  assert.equal(nextReplyToSpeak(messages, 'a1'), null)
  assert.equal(nextReplyToSpeak([...messages, { id: 'u2', role: 'user', content: 'More' }], 'a1'), null)
  assert.equal(nextReplyToSpeak([], null), null)
})

test('a tool card without a recorded outcome is unknown, not completed', () => {
  assert.equal(toolOutcome({ outcome: 'failed' }), 'failed')
  assert.equal(toolOutcome({ outcome: 'succeeded' }), 'succeeded')
  assert.equal(toolOutcome({ tool_result: { success: false } }), 'failed')
  assert.equal(toolOutcome({}), 'unknown')
  assert.equal(toolOutcome({ outcome: 'unknown', tool_result: undefined }), 'unknown')
})

test('addReply puts a card for each run the turn started before the reply, once', () => {
  const user = { id: 'u1', role: 'user', content: 'Write a post', created_at: 't0' }
  const reply = { id: 'a1', role: 'assistant', content: 'On it', created_at: 't1' }
  const thread = addReply([user], reply, ['run-1'])
  assert.deepEqual(
    thread.map((m) => [m.id, m.agent_run_id ?? null]),
    [['u1', null], ['agent-run-run-1', 'run-1'], ['a1', null]]
  )
  assert.equal(addReply(thread, reply, ['run-1']), thread)
  assert.deepEqual(addReply([user], reply, []).map((m) => m.id), ['u1', 'a1'])
})

test('readAgentRunIds keeps only ids', () => {
  assert.deepEqual(readAgentRunIds(['r1', null, 3, '']), ['r1'])
  assert.deepEqual(readAgentRunIds(undefined), [])
})
