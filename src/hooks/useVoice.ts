import { useState, useRef, useCallback, useEffect } from 'react'
import { useMutation } from '@tanstack/react-query'
import { avatarApi } from '@/api/avatar'
import { useWorkspace } from './useWorkspace'

function microphoneErrorMessage(error: unknown): string {
  const name = (error as { name?: string } | null)?.name
  if (name === 'NotAllowedError' || name === 'SecurityError') {
    return 'Microphone access is blocked. Allow it in your browser to use voice, or type instead.'
  }
  if (name === 'NotFoundError' || name === 'OverconstrainedError') {
    return 'No microphone was found. Connect one, or type instead.'
  }
  if (name === 'NotReadableError') {
    return 'Your microphone is in use by another app. Close it there, or type instead.'
  }
  return "Couldn't start recording. Try again, or type instead."
}

/**
 * Records one voice message. The microphone is released on Stop, on cancel and
 * on unmount, and also when permission arrives after the recording was
 * cancelled. A stopped recording is kept until the caller discards it, so a
 * failed transcription can be retried without recording again.
 */
export function useVoiceRecording() {
  const [isRecording, setIsRecording] = useState(false)
  const [isStarting, setIsStarting] = useState(false)
  const [audioBlob, setAudioBlob] = useState<Blob | null>(null)
  const [error, setError] = useState<string | null>(null)
  const recorderRef = useRef<MediaRecorder | null>(null)
  const streamRef = useRef<MediaStream | null>(null)
  const chunksRef = useRef<Blob[]>([])
  const discardRef = useRef(false)
  // Each start gets a number; cancelling bumps it, so a permission prompt that
  // resolves afterwards knows to hand the microphone straight back.
  const attemptRef = useRef(0)

  const releaseStream = useCallback(() => {
    streamRef.current?.getTracks().forEach((track) => track.stop())
    streamRef.current = null
  }, [])

  const startRecording = useCallback(async () => {
    if (recorderRef.current && recorderRef.current.state !== 'inactive') return
    const attempt = ++attemptRef.current
    setError(null)
    setAudioBlob(null)
    setIsStarting(true)

    let stream: MediaStream
    try {
      if (!navigator.mediaDevices?.getUserMedia || typeof MediaRecorder === 'undefined') {
        throw Object.assign(new Error('unsupported'), { name: 'Unsupported' })
      }
      stream = await navigator.mediaDevices.getUserMedia({ audio: true })
    } catch (err) {
      if (attempt === attemptRef.current) {
        setIsStarting(false)
        setError(
          (err as { name?: string }).name === 'Unsupported'
            ? "This browser can't record audio. Type your message instead."
            : microphoneErrorMessage(err)
        )
      }
      return
    }

    if (attempt !== attemptRef.current) {
      // Cancelled while the permission prompt was open.
      stream.getTracks().forEach((track) => track.stop())
      return
    }
    streamRef.current = stream

    try {
      const mimeType = MediaRecorder.isTypeSupported('audio/webm;codecs=opus')
        ? 'audio/webm;codecs=opus'
        : MediaRecorder.isTypeSupported('audio/mp4')
          ? 'audio/mp4'
          : ''
      const recorder = new MediaRecorder(stream, mimeType ? { mimeType } : undefined)
      chunksRef.current = []
      discardRef.current = false

      recorder.ondataavailable = (e) => {
        if (e.data.size > 0) chunksRef.current.push(e.data)
      }
      recorder.onstop = () => {
        releaseStream()
        if (!discardRef.current && chunksRef.current.length > 0) {
          setAudioBlob(new Blob(chunksRef.current, { type: recorder.mimeType || mimeType || 'audio/webm' }))
        }
        chunksRef.current = []
        if (recorderRef.current === recorder) recorderRef.current = null
      }
      recorder.onerror = () => {
        discardRef.current = true
        setError('Recording stopped unexpectedly. Try again, or type instead.')
        setIsRecording(false)
        if (recorder.state !== 'inactive') recorder.stop()
        releaseStream()
      }

      recorderRef.current = recorder
      recorder.start(250)
      setIsRecording(true)
    } catch (err) {
      releaseStream()
      setError(microphoneErrorMessage(err))
    } finally {
      setIsStarting(false)
    }
  }, [releaseStream])

  /** Deliberate Stop: keeps the recording for transcription. */
  const stopRecording = useCallback(() => {
    const recorder = recorderRef.current
    if (recorder && recorder.state !== 'inactive') {
      discardRef.current = false
      recorder.stop()
    }
    setIsRecording(false)
  }, [])

  /** Cancel: stops any recording or pending permission request and keeps nothing. */
  const cancelRecording = useCallback(() => {
    attemptRef.current += 1
    const recorder = recorderRef.current
    if (recorder && recorder.state !== 'inactive') {
      discardRef.current = true
      recorder.stop()
    }
    releaseStream()
    chunksRef.current = []
    setIsRecording(false)
    setIsStarting(false)
    setAudioBlob(null)
  }, [releaseStream])

  /** Drops a stopped recording, e.g. after transcription or when the user discards it. */
  const discardRecording = useCallback(() => {
    setAudioBlob(null)
  }, [])

  const clearError = useCallback(() => setError(null), [])

  useEffect(() => cancelRecording, [cancelRecording])

  return {
    startRecording,
    stopRecording,
    cancelRecording,
    discardRecording,
    clearError,
    audioBlob,
    isRecording,
    isStarting,
    error,
  }
}

/**
 * Turns assistant replies into playable audio. Call `synthesize` once per reply;
 * `clearAudio` stops playback and ignores any synthesis still in flight.
 */
export function useVoiceSynthesis() {
  const { workspaceId } = useWorkspace()
  const [audioUrl, setAudioUrl] = useState<string | null>(null)
  const generationRef = useRef(0)

  const { mutate, isPending, error } = useMutation({
    mutationFn: async (text: string) => {
      const generation = generationRef.current
      const blob = await avatarApi.synthesizeVoice(workspaceId, text)
      return { blob, generation }
    },
    onSuccess: ({ blob, generation }) => {
      if (generation !== generationRef.current) return
      setAudioUrl((previous) => {
        if (previous) URL.revokeObjectURL(previous)
        return URL.createObjectURL(blob)
      })
    },
  })

  const clearAudio = useCallback(() => {
    generationRef.current += 1
    setAudioUrl((previous) => {
      if (previous) URL.revokeObjectURL(previous)
      return null
    })
  }, [])

  useEffect(() => clearAudio, [clearAudio])

  return {
    synthesize: mutate,
    audioUrl,
    isLoading: isPending,
    error,
    clearAudio,
  }
}

export function useVoiceTranscription() {
  const { workspaceId } = useWorkspace()

  const { mutateAsync, isPending, error, reset } = useMutation({
    mutationFn: (audioBlob: Blob) => avatarApi.transcribeVoice(workspaceId, audioBlob),
  })

  return {
    transcribe: mutateAsync,
    isLoading: isPending,
    error,
    reset,
  }
}
