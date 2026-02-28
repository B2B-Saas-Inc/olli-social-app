import { useState, useRef, useCallback } from 'react'
import { useMutation } from '@tanstack/react-query'
import { avatarApi } from '@/api/avatar'
import { useWorkspace } from './useWorkspace'

export function useVoiceRecording() {
  const [isRecording, setIsRecording] = useState(false)
  const [audioBlob, setAudioBlob] = useState<Blob | null>(null)
  const mediaRecorderRef = useRef<MediaRecorder | null>(null)
  const chunksRef = useRef<Blob[]>([])

  const startRecording = useCallback(async () => {
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true })

      // Prefer webm, fallback to mp4
      const mimeType = MediaRecorder.isTypeSupported('audio/webm;codecs=opus')
        ? 'audio/webm;codecs=opus'
        : MediaRecorder.isTypeSupported('audio/mp4')
          ? 'audio/mp4'
          : ''

      const recorder = new MediaRecorder(stream, mimeType ? { mimeType } : undefined)
      chunksRef.current = []

      recorder.ondataavailable = (e) => {
        if (e.data.size > 0) {
          chunksRef.current.push(e.data)
        }
      }

      recorder.onstop = () => {
        const blob = new Blob(chunksRef.current, { type: recorder.mimeType || 'audio/webm' })
        setAudioBlob(blob)
        stream.getTracks().forEach((track) => track.stop())
      }

      mediaRecorderRef.current = recorder
      recorder.start(100) // Collect data every 100ms
      setIsRecording(true)
      setAudioBlob(null)
    } catch (error) {
      console.error('Failed to start recording:', error)
    }
  }, [])

  const stopRecording = useCallback(() => {
    if (mediaRecorderRef.current && mediaRecorderRef.current.state !== 'inactive') {
      mediaRecorderRef.current.stop()
      setIsRecording(false)
    }
  }, [])

  const clearRecording = useCallback(() => {
    setAudioBlob(null)
    chunksRef.current = []
  }, [])

  return { startRecording, stopRecording, clearRecording, audioBlob, isRecording }
}

export function useVoiceSynthesis() {
  const { workspaceId } = useWorkspace()
  const [audioUrl, setAudioUrl] = useState<string | null>(null)

  const mutation = useMutation({
    mutationFn: (text: string) => avatarApi.synthesizeVoice(workspaceId, text),
    onSuccess: (blob) => {
      // Revoke previous URL to prevent memory leak
      if (audioUrl) {
        URL.revokeObjectURL(audioUrl)
      }
      const url = URL.createObjectURL(blob)
      setAudioUrl(url)
    },
  })

  const synthesize = useCallback(
    (text: string) => {
      mutation.mutate(text)
    },
    [mutation]
  )

  const clearAudio = useCallback(() => {
    if (audioUrl) {
      URL.revokeObjectURL(audioUrl)
      setAudioUrl(null)
    }
  }, [audioUrl])

  return {
    synthesize,
    audioUrl,
    isLoading: mutation.isPending,
    error: mutation.error,
    clearAudio,
  }
}

export function useVoiceTranscription() {
  const { workspaceId } = useWorkspace()
  const [transcript, setTranscript] = useState<string | null>(null)

  const mutation = useMutation({
    mutationFn: (audioBlob: Blob) => avatarApi.transcribeVoice(workspaceId, audioBlob),
    onSuccess: (data) => {
      setTranscript(data.text)
    },
  })

  const transcribe = useCallback(
    (audioBlob: Blob) => {
      mutation.mutate(audioBlob)
    },
    [mutation]
  )

  const clearTranscript = useCallback(() => {
    setTranscript(null)
  }, [])

  return {
    transcribe,
    transcript,
    isLoading: mutation.isPending,
    error: mutation.error,
    clearTranscript,
  }
}
