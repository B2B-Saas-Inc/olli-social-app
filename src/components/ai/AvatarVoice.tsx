import { useRef, useEffect, useCallback } from 'react'
import { Button } from '@/components/ui/button'
import { Mic, MicOff, Volume2, VolumeX, Loader2, X } from 'lucide-react'
import { cn } from '@/lib/utils'

interface AvatarVoiceProps {
  isRecording: boolean
  isStarting?: boolean
  onStartRecording: () => void
  onStopRecording: () => void
  /** Stops recording and throws the audio away. */
  onCancelRecording?: () => void
  audioUrl: string | null
  isSynthesizing: boolean
  isTranscribing: boolean
  /** The mic can't start while a reply or an earlier recording is pending. */
  recordDisabled?: boolean
  voiceEnabled: boolean
  onToggleVoice: () => void
}

function WaveformIndicator() {
  return (
    <div className="flex items-center gap-0.5 h-4">
      {Array.from({ length: 5 }).map((_, i) => (
        <div
          key={i}
          className="w-1 bg-status-negative-fill rounded-full animate-pulse"
          style={{
            height: `${8 + Math.random() * 12}px`,
            animationDelay: `${i * 100}ms`,
            animationDuration: '0.5s',
          }}
        />
      ))}
    </div>
  )
}

export function AvatarVoice({
  isRecording,
  isStarting = false,
  onStartRecording,
  onStopRecording,
  onCancelRecording,
  audioUrl,
  isSynthesizing,
  isTranscribing,
  recordDisabled = false,
  voiceEnabled,
  onToggleVoice,
}: AvatarVoiceProps) {
  const audioRef = useRef<HTMLAudioElement | null>(null)

  // Play a new reply when voice is on; stop as soon as it is muted or cleared.
  useEffect(() => {
    const audio = audioRef.current
    if (!audio) return
    if (audioUrl && voiceEnabled) {
      audio.src = audioUrl
      audio.play().catch(() => {
        // Autoplay might be blocked by browser
      })
    } else {
      audio.pause()
      audio.removeAttribute('src')
      audio.load()
    }
  }, [audioUrl, voiceEnabled])

  const handleRecordToggle = useCallback(() => {
    if (isRecording) {
      onStopRecording()
    } else {
      onStartRecording()
    }
  }, [isRecording, onStartRecording, onStopRecording])

  return (
    <div className="flex items-center gap-2 px-4 py-2 border-t bg-muted/30">
      {/* Hidden audio element for playback */}
      <audio ref={audioRef} className="hidden" />

      {/* Record Button */}
      <Button
        variant={isRecording ? 'destructive' : 'outline'}
        size="sm"
        onClick={handleRecordToggle}
        disabled={isTranscribing || isStarting || (!isRecording && recordDisabled)}
        className={cn('h-8 gap-1.5', isRecording && 'animate-pulse')}
      >
        {isStarting ? (
          <>
            <Loader2 className="h-3.5 w-3.5 animate-spin" />
            <span className="text-xs">Starting...</span>
          </>
        ) : isTranscribing ? (
          <>
            <Loader2 className="h-3.5 w-3.5 animate-spin" />
            <span className="text-xs">Transcribing...</span>
          </>
        ) : isRecording ? (
          <>
            <MicOff className="h-3.5 w-3.5" />
            <span className="text-xs">Stop</span>
          </>
        ) : (
          <>
            <Mic className="h-3.5 w-3.5" />
            <span className="text-xs">Voice</span>
          </>
        )}
      </Button>

      {/* Waveform while recording */}
      {isRecording && <WaveformIndicator />}

      {isRecording && onCancelRecording && (
        <Button
          variant="ghost"
          size="sm"
          onClick={onCancelRecording}
          className="h-8 gap-1 text-xs"
          title="Cancel recording"
        >
          <X className="h-3.5 w-3.5" />
          Cancel
        </Button>
      )}

      {/* Synthesizing indicator */}
      {isSynthesizing && (
        <div className="flex items-center gap-1 text-xs text-muted-foreground">
          <Loader2 className="h-3 w-3 animate-spin" />
          <span>Generating audio...</span>
        </div>
      )}

      {/* Mute Toggle for voice responses */}
      <div className="ml-auto">
        <Button
          variant="ghost"
          size="sm"
          onClick={onToggleVoice}
          className="h-8 w-8 p-0"
          title={voiceEnabled ? 'Mute voice responses' : 'Enable voice responses'}
        >
          {voiceEnabled ? (
            <Volume2 className="h-3.5 w-3.5 text-primary" />
          ) : (
            <VolumeX className="h-3.5 w-3.5 text-muted-foreground" />
          )}
        </Button>
      </div>
    </div>
  )
}
