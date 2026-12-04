import { useRef, useState } from 'react'
import { ImagePlus, X } from 'lucide-react'
import toast from 'react-hot-toast'
import { assetsApi } from '@/api/assets'
import { Button } from '@/components/ui/button'
import { apiErrorMessage } from '@/utils/apiError'

export interface AttachedImage {
  id: string
  name: string
}

interface Props {
  workspaceId: string
  value: AttachedImage | null
  onChange: (image: AttachedImage | null) => void
}

/** Uploads one image to the workspace library and attaches it to a post. */
export function ImageAttachment({ workspaceId, value, onChange }: Props) {
  const input = useRef<HTMLInputElement>(null)
  const [uploading, setUploading] = useState(false)

  const upload = async (file: File) => {
    setUploading(true)
    try {
      const form = new FormData()
      form.append('asset[name]', file.name.slice(0, 255))
      form.append('asset[asset_type]', 'image')
      form.append('asset[file]', file)
      const asset = await assetsApi.createWithFile(workspaceId, form)
      onChange({ id: asset.id, name: asset.name })
    } catch (error) {
      toast.error(apiErrorMessage(error, 'The image did not upload.'))
    } finally {
      setUploading(false)
    }
  }

  return (
    <div className="flex items-center gap-2">
      <input
        ref={input}
        type="file"
        accept="image/jpeg,image/png,image/gif,image/webp"
        className="sr-only"
        aria-label="Image file"
        onChange={(e) => {
          const file = e.target.files?.[0]
          if (file) upload(file)
          e.target.value = ''
        }}
      />
      {value ? (
        <>
          <span className="max-w-64 truncate text-sm">{value.name}</span>
          <Button type="button" variant="ghost" size="sm" onClick={() => onChange(null)}>
            <X className="mr-1 h-3.5 w-3.5" /> Remove image
          </Button>
        </>
      ) : (
        <Button type="button" variant="outline" size="sm" disabled={uploading} onClick={() => input.current?.click()}>
          <ImagePlus className="mr-1 h-3.5 w-3.5" /> {uploading ? 'Uploading...' : 'Add image'}
        </Button>
      )}
    </div>
  )
}
