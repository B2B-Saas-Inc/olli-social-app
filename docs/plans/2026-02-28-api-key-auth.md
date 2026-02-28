# API Key Authentication Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Allow users to generate named API keys in their profile settings that can authenticate API requests in place of JWT tokens.

**Architecture:** Add an `ApiKey` model storing a bcrypt digest + prefix for fast lookup. Override `authenticate_user!` in `ApplicationController` to detect and validate API keys (`Authorization: Bearer olli_sk_...` or `X-API-Key: olli_sk_...`) before falling through to the existing devise-jwt strategy. Expose CRUD endpoints under `/api/v1/profile/api_keys` and add a management card to the ProfileTab frontend.

**Tech Stack:** Rails 8, BCrypt (already bundled via Devise), RSpec, React 18, TypeScript, shadcn/ui (Card, Dialog, Button, Input, Table, Badge — all already in project)

---

### Task 1: Migration + ApiKey Model

**Files:**
- Create: `db/migrate/20260228200000_create_api_keys.rb`
- Create: `app/models/api_key.rb`
- Create: `spec/factories/api_keys.rb`
- Create: `spec/models/api_key_spec.rb`

**Step 1: Write the failing model spec**

Create `spec/models/api_key_spec.rb`:

```ruby
# frozen_string_literal: true

require "rails_helper"

RSpec.describe ApiKey, type: :model do
  let(:user) { create(:user) }

  describe ".generate_for" do
    it "creates a new ApiKey and returns the raw token" do
      result = ApiKey.generate_for(user, name: "CI Pipeline")

      expect(result[:api_key]).to be_a(ApiKey)
      expect(result[:api_key]).to be_persisted
      expect(result[:token]).to start_with("olli_sk_")
      expect(result[:token].length).to be > 20
    end

    it "stores a bcrypt digest, not the raw token" do
      result = ApiKey.generate_for(user, name: "CI Pipeline")

      expect(result[:api_key].token_digest).not_to eq(result[:token])
      expect(BCrypt::Password.new(result[:api_key].token_digest)).to eq(result[:token])
    end

    it "stores the token prefix for fast lookup" do
      result = ApiKey.generate_for(user, name: "CI Pipeline")

      expect(result[:api_key].token_prefix).to eq(result[:token][0, 16])
    end

    it "raises when user has 10 keys" do
      create_list(:api_key, 10, user: user)
      expect {
        ApiKey.generate_for(user, name: "One Too Many")
      }.to raise_error(ActiveRecord::RecordInvalid, /Maximum of 10/)
    end
  end

  describe ".authenticate" do
    let!(:result) { ApiKey.generate_for(user, name: "Test Key") }
    let(:raw_token) { result[:token] }

    it "returns the ApiKey for a valid token" do
      found = ApiKey.authenticate(raw_token)
      expect(found).to eq(result[:api_key])
    end

    it "returns nil for an invalid token" do
      expect(ApiKey.authenticate("olli_sk_notvalid")).to be_nil
    end

    it "returns nil for a non-API-key string" do
      expect(ApiKey.authenticate("some.jwt.token")).to be_nil
    end

    it "returns nil for nil" do
      expect(ApiKey.authenticate(nil)).to be_nil
    end
  end

  describe "validations" do
    it "requires a name" do
      key = build(:api_key, user: user, name: "")
      expect(key).not_to be_valid
      expect(key.errors[:name]).to be_present
    end
  end
end
```

**Step 2: Run the spec to verify it fails**

```bash
bundle exec rspec spec/models/api_key_spec.rb
```
Expected: `LoadError` or `NameError: uninitialized constant ApiKey`

**Step 3: Create the migration**

Create `db/migrate/20260228200000_create_api_keys.rb`:

```ruby
class CreateApiKeys < ActiveRecord::Migration[8.0]
  def change
    create_table :api_keys, id: :uuid do |t|
      t.references :user, null: false, foreign_key: true, type: :uuid
      t.string :name, null: false
      t.string :token_prefix, null: false
      t.string :token_digest, null: false
      t.datetime :last_used_at

      t.timestamps
    end

    add_index :api_keys, :token_prefix
    add_index :api_keys, [:user_id, :token_prefix]
  end
end
```

**Step 4: Run the migration**

```bash
bundle exec rails db:migrate
bundle exec rails db:migrate RAILS_ENV=test
```
Expected: Migration runs without errors.

**Step 5: Create the model**

Create `app/models/api_key.rb`:

```ruby
class ApiKey < ApplicationRecord
  belongs_to :user

  TOKEN_PREFIX = "olli_sk_"
  MAX_KEYS_PER_USER = 10

  validates :name, presence: true, length: { maximum: 100 }
  validates :token_prefix, presence: true
  validates :token_digest, presence: true
  validate :user_key_limit, on: :create

  def self.generate_for(user, name:)
    raw_token = "#{TOKEN_PREFIX}#{SecureRandom.hex(32)}"
    api_key = user.api_keys.create!(
      name: name,
      token_prefix: raw_token[0, 16],
      token_digest: BCrypt::Password.create(raw_token)
    )
    { api_key: api_key, token: raw_token }
  end

  def self.authenticate(raw_token)
    return nil unless raw_token&.start_with?(TOKEN_PREFIX)

    prefix = raw_token[0, 16]
    candidates = where(token_prefix: prefix).includes(:user)
    candidates.find { |k| BCrypt::Password.new(k.token_digest) == raw_token }
  end

  private

  def user_key_limit
    return unless user
    if user.api_keys.count >= MAX_KEYS_PER_USER
      errors.add(:base, "Maximum of #{MAX_KEYS_PER_USER} API keys allowed per user")
    end
  end
end
```

**Step 6: Create the factory**

Create `spec/factories/api_keys.rb`:

```ruby
# frozen_string_literal: true

FactoryBot.define do
  factory :api_key do
    association :user
    name { "Test Key" }
    token_prefix { "olli_sk_testpre" }
    token_digest { BCrypt::Password.create("olli_sk_testprefix_placeholder") }
    last_used_at { nil }
  end
end
```

**Step 7: Add association to User model**

Edit `app/models/user.rb` — add after the `has_many :oauth_tokens` line:

```ruby
has_many :api_keys, dependent: :destroy
```

**Step 8: Run the spec to verify it passes**

```bash
bundle exec rspec spec/models/api_key_spec.rb
```
Expected: All examples pass.

**Step 9: Commit**

```bash
git add db/migrate/20260228200000_create_api_keys.rb db/schema.rb \
        app/models/api_key.rb app/models/user.rb \
        spec/factories/api_keys.rb spec/models/api_key_spec.rb
git commit -m "feat: add ApiKey model with bcrypt digest and prefix-based lookup"
```

---

### Task 2: ApiKey Serializer

**Files:**
- Create: `app/serializers/api_key_serializer.rb`

**Step 1: Create the serializer**

Create `app/serializers/api_key_serializer.rb`:

```ruby
class ApiKeySerializer
  include JSONAPI::Serializer

  # Never expose token_digest. token_prefix helps users identify which key is which.
  attributes :name, :token_prefix, :last_used_at, :created_at
end
```

**Step 2: Commit**

```bash
git add app/serializers/api_key_serializer.rb
git commit -m "feat: add ApiKeySerializer (name, prefix, last_used_at)"
```

---

### Task 3: ApiKey Controller + Routes

**Files:**
- Create: `app/controllers/api/v1/api_keys_controller.rb`
- Modify: `config/routes.rb`
- Create: `spec/requests/api/v1/api_keys_spec.rb`

**Step 1: Write the failing request spec**

Create `spec/requests/api/v1/api_keys_spec.rb`:

```ruby
# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Api::V1::ApiKeys", type: :request do
  let(:user) { create(:user) }
  let(:headers) { auth_headers_for(user) }

  describe "GET /api/v1/profile/api_keys" do
    before { ApiKey.generate_for(user, name: "My Key") }

    it "returns the user's API keys" do
      get "/api/v1/profile/api_keys", headers: headers
      expect(response).to have_http_status(:ok)
      data = response.parsed_body["data"]
      expect(data.length).to eq(1)
      expect(data.first["attributes"]["name"]).to eq("My Key")
      expect(data.first["attributes"]).not_to have_key("token_digest")
    end

    it "returns 401 without auth" do
      get "/api/v1/profile/api_keys"
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "POST /api/v1/profile/api_keys" do
    it "creates an API key and returns the raw token once" do
      expect {
        post "/api/v1/profile/api_keys",
          params: { name: "My Key" },
          headers: headers
      }.to change(ApiKey, :count).by(1)

      expect(response).to have_http_status(:created)
      body = response.parsed_body
      expect(body["data"]["attributes"]["name"]).to eq("My Key")
      expect(body["token"]).to start_with("olli_sk_")
    end

    it "returns 422 without a name" do
      post "/api/v1/profile/api_keys", params: {}, headers: headers
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "returns 422 when at the 10-key limit" do
      create_list(:api_key, 10, user: user)
      post "/api/v1/profile/api_keys", params: { name: "One Too Many" }, headers: headers
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe "DELETE /api/v1/profile/api_keys/:id" do
    let!(:api_key) { ApiKey.generate_for(user, name: "To Delete")[:api_key] }

    it "deletes the API key" do
      expect {
        delete "/api/v1/profile/api_keys/#{api_key.id}", headers: headers
      }.to change(ApiKey, :count).by(-1)
      expect(response).to have_http_status(:no_content)
    end

    it "returns 404 for another user's key" do
      other_key = ApiKey.generate_for(create(:user), name: "Other")[:api_key]
      delete "/api/v1/profile/api_keys/#{other_key.id}", headers: headers
      expect(response).to have_http_status(:not_found)
    end
  end
end
```

**Step 2: Run the spec to verify it fails**

```bash
bundle exec rspec spec/requests/api/v1/api_keys_spec.rb
```
Expected: Routing errors or 404s.

**Step 3: Create the controller**

Create `app/controllers/api/v1/api_keys_controller.rb`:

```ruby
module Api
  module V1
    class ApiKeysController < BaseController
      # GET /api/v1/profile/api_keys
      def index
        keys = current_user.api_keys.order(created_at: :desc)
        render json: { data: ApiKeySerializer.new(keys).serializable_hash[:data] }
      end

      # POST /api/v1/profile/api_keys
      def create
        result = ApiKey.generate_for(current_user, name: params.require(:name))
        render json: {
          data: ApiKeySerializer.new(result[:api_key]).serializable_hash[:data],
          token: result[:token]
        }, status: :created
      rescue ActionController::ParameterMissing
        render_error("Name is required", status: :unprocessable_entity, code: "bad_request")
      rescue ActiveRecord::RecordInvalid => e
        render_error(e.record.errors.full_messages.join(", "), status: :unprocessable_entity, code: "unprocessable_entity")
      end

      # DELETE /api/v1/profile/api_keys/:id
      def destroy
        key = current_user.api_keys.find(params[:id])
        key.destroy!
        head :no_content
      end
    end
  end
end
```

**Step 4: Add routes**

Edit `config/routes.rb`. Find the `resource :profile` line:

```ruby
resource :profile, controller: "users", only: [:show, :update, :destroy]
```

Replace with:

```ruby
resource :profile, controller: "users", only: [:show, :update, :destroy] do
  resources :api_keys, only: [:index, :create, :destroy]
end
```

**Step 5: Run the spec to verify it passes**

```bash
bundle exec rspec spec/requests/api/v1/api_keys_spec.rb
```
Expected: All examples pass.

**Step 6: Commit**

```bash
git add app/controllers/api/v1/api_keys_controller.rb \
        app/serializers/api_key_serializer.rb \
        config/routes.rb \
        spec/requests/api/v1/api_keys_spec.rb
git commit -m "feat: add ApiKeysController with index/create/destroy endpoints"
```

---

### Task 4: ApplicationController — API Key Authentication

**Files:**
- Modify: `app/controllers/application_controller.rb`
- Create: `spec/requests/api/v1/api_key_auth_spec.rb`

**Step 1: Write the failing integration spec**

Create `spec/requests/api/v1/api_key_auth_spec.rb`:

```ruby
# frozen_string_literal: true

require "rails_helper"

RSpec.describe "API key authentication", type: :request do
  let(:user) { create(:user) }
  let!(:result) { ApiKey.generate_for(user, name: "Test Key") }
  let(:raw_token) { result[:token] }
  let(:api_key) { result[:api_key] }

  describe "Authorization: Bearer olli_sk_... header" do
    it "authenticates the request as the key owner" do
      get "/api/v1/profile", headers: { "Authorization" => "Bearer #{raw_token}" }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("data", "attributes", "email")).to eq(user.email)
    end

    it "updates last_used_at on successful auth" do
      expect {
        get "/api/v1/profile", headers: { "Authorization" => "Bearer #{raw_token}" }
      }.to change { api_key.reload.last_used_at }.from(nil)
    end

    it "returns 401 for an invalid API key" do
      get "/api/v1/profile",
        headers: { "Authorization" => "Bearer olli_sk_totallyfaketoken00000000000000000" }
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "X-API-Key header" do
    it "authenticates the request via X-API-Key" do
      get "/api/v1/profile", headers: { "X-API-Key" => raw_token }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("data", "attributes", "email")).to eq(user.email)
    end

    it "returns 401 for an invalid X-API-Key" do
      get "/api/v1/profile",
        headers: { "X-API-Key" => "olli_sk_totallyfaketoken00000000000000000" }
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "JWT still works" do
    it "authenticates normally with a JWT token" do
      get "/api/v1/profile", headers: auth_headers_for(user)
      expect(response).to have_http_status(:ok)
    end
  end
end
```

**Step 2: Run the spec to verify it fails**

```bash
bundle exec rspec spec/requests/api/v1/api_key_auth_spec.rb
```
Expected: Failures — `olli_sk_` Bearer tokens return 401 (Devise doesn't know about them).

**Step 3: Override `authenticate_user!` in ApplicationController**

Edit `app/controllers/application_controller.rb`. Add the override and helper method. The file currently has `before_action :authenticate_user!` at the top. Add after the `include` lines:

```ruby
class ApplicationController < ActionController::API
  include Devise::Controllers::Helpers
  include Pundit::Authorization
  include Pagy::Backend

  before_action :authenticate_user!

  # ... existing rescue_from lines ...

  private

  # Override Devise's authenticate_user! to also accept API keys.
  # Checks Authorization: Bearer olli_sk_... and X-API-Key headers
  # before falling through to the JWT strategy.
  def authenticate_user!
    if (raw_token = extract_api_key_token)
      api_key = ApiKey.authenticate(raw_token)
      if api_key
        api_key.update_column(:last_used_at, Time.current)
        warden.set_user(api_key.user, scope: :user, store: false)
        return
      else
        return unauthorized_error
      end
    end
    super
  end

  def extract_api_key_token
    auth_header = request.headers["Authorization"]
    if auth_header&.start_with?("Bearer olli_sk_")
      return auth_header.delete_prefix("Bearer ")
    end
    request.headers["X-API-Key"].presence
  end

  # ... rest of existing private methods unchanged ...
end
```

The key detail: `warden.set_user(user, scope: :user, store: false)` registers the user in Warden's env for this request so `current_user` resolves to the API key's owner for the rest of the request lifecycle.

**Step 4: Run the spec to verify it passes**

```bash
bundle exec rspec spec/requests/api/v1/api_key_auth_spec.rb
```
Expected: All examples pass.

**Step 5: Run the full suite to make sure nothing broke**

```bash
bundle exec rspec
```
Expected: All previously-passing specs still pass.

**Step 6: Commit**

```bash
git add app/controllers/application_controller.rb \
        spec/requests/api/v1/api_key_auth_spec.rb
git commit -m "feat: add API key authentication via Authorization: Bearer and X-API-Key headers"
```

---

### Task 5: Frontend — Type + API Client

**Files:**
- Modify: `src/types/api.ts`
- Create: `src/api/apiKeys.ts`

**Step 1: Add the ApiKey type**

Edit `src/types/api.ts`. Append at the end of the file:

```typescript
export interface ApiKey {
  id: string
  name: string
  token_prefix: string
  last_used_at: string | null
  created_at: string
}

export interface CreateApiKeyResponse {
  data: { id: string; type: string; attributes: ApiKey }
  token: string  // raw token returned only on creation
}
```

**Step 2: Create the API client**

Create `src/api/apiKeys.ts`:

```typescript
import { apiClient } from './client'
import type { ApiKey, CreateApiKeyResponse, JsonApiListResponse, JsonApiResource } from '@/types'

function toApiKey(resource: JsonApiResource<ApiKey>): ApiKey {
  return { id: resource.id, ...resource.attributes }
}

export const apiKeysApi = {
  async list(): Promise<ApiKey[]> {
    const response = await apiClient.get<JsonApiListResponse<ApiKey>>('/profile/api_keys')
    return response.data.data.map(toApiKey)
  },

  async create(name: string): Promise<{ apiKey: ApiKey; token: string }> {
    const response = await apiClient.post<CreateApiKeyResponse>('/profile/api_keys', { name })
    return {
      apiKey: toApiKey(response.data.data),
      token: response.data.token,
    }
  },

  async revoke(id: string): Promise<void> {
    await apiClient.delete(`/profile/api_keys/${id}`)
  },
}
```

**Step 3: Commit**

```bash
git add src/types/api.ts src/api/apiKeys.ts
git commit -m "feat: add ApiKey type and apiKeysApi client"
```

---

### Task 6: Frontend — API Keys Card in ProfileTab

**Files:**
- Modify: `src/pages/app/settings/ProfileTab.tsx`

**Step 1: Update ProfileTab.tsx**

The full updated file. The existing profile form card stays unchanged; a new "API Keys" card is appended below it.

```tsx
import { useState } from 'react'
import { useAuthStore } from '@/stores/authStore'
import { useAuth } from '@/hooks/useAuth'
import { Card, CardContent, CardHeader, CardTitle, CardDescription } from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Button } from '@/components/ui/button'
import { Textarea } from '@/components/ui/textarea'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Badge } from '@/components/ui/badge'
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogFooter,
} from '@/components/ui/dialog'
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table'
import { getInitials } from '@/lib/utils'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { apiKeysApi } from '@/api/apiKeys'
import type { ApiKey } from '@/types'

const profileSchema = z.object({
  display_name: z.string().min(1, 'Name is required'),
  job_title: z.string().optional(),
  ai_instructions: z.string().optional(),
})

type ProfileForm = z.infer<typeof profileSchema>

export function ProfileTab() {
  const user = useAuthStore((s) => s.user)
  const { updateProfile, updateProfileLoading } = useAuth()
  const { register, handleSubmit, formState: { errors } } = useForm<ProfileForm>({
    resolver: zodResolver(profileSchema),
    defaultValues: {
      display_name: user?.display_name || '',
      job_title: user?.job_title || '',
      ai_instructions: user?.ai_instructions || '',
    },
  })

  const onSubmit = (data: ProfileForm) => {
    updateProfile(data)
  }

  return (
    <div className="space-y-6">
      {/* ── Existing profile form card (unchanged) ── */}
      <Card>
        <CardHeader>
          <CardTitle>Profile Information</CardTitle>
        </CardHeader>
        <CardContent className="space-y-4">
          <div className="flex items-center gap-4">
            <Avatar className="h-16 w-16">
              <AvatarImage src={user?.photo_url || undefined} />
              <AvatarFallback className="text-lg">
                {getInitials(user?.display_name || user?.email || '?')}
              </AvatarFallback>
            </Avatar>
            <div>
              <p className="font-medium">{user?.display_name || 'No name set'}</p>
              <p className="text-sm text-muted-foreground">{user?.email}</p>
            </div>
          </div>
          <form onSubmit={handleSubmit(onSubmit)} className="space-y-4">
            <div className="grid gap-4 sm:grid-cols-2">
              <div className="space-y-2">
                <Label>Display Name</Label>
                <Input {...register('display_name')} placeholder="Your name" />
                {errors.display_name && (
                  <p className="text-sm text-destructive">{errors.display_name.message}</p>
                )}
              </div>
              <div className="space-y-2">
                <Label>Email</Label>
                <Input defaultValue={user?.email || ''} disabled />
              </div>
              <div className="space-y-2">
                <Label>Job Title</Label>
                <Input {...register('job_title')} placeholder="e.g. Marketing Manager" />
              </div>
            </div>
            <div className="space-y-2">
              <Label>Personal AI Instructions</Label>
              <Textarea
                {...register('ai_instructions')}
                placeholder="Tell the AI about your writing style, preferences, or anything it should know about you..."
                rows={4}
              />
              <p className="text-xs text-muted-foreground">
                These instructions help personalize AI-generated content to match your voice and style.
              </p>
            </div>
            <div className="flex justify-end">
              <Button type="submit" disabled={updateProfileLoading}>
                {updateProfileLoading ? 'Saving…' : 'Save Changes'}
              </Button>
            </div>
          </form>
        </CardContent>
      </Card>

      {/* ── API Keys card ── */}
      <ApiKeysCard />
    </div>
  )
}

function ApiKeysCard() {
  const queryClient = useQueryClient()
  const [createOpen, setCreateOpen] = useState(false)
  const [newKeyName, setNewKeyName] = useState('')
  const [revealedToken, setRevealedToken] = useState<string | null>(null)
  const [copied, setCopied] = useState(false)

  const { data: keys = [], isLoading } = useQuery({
    queryKey: ['api_keys'],
    queryFn: () => apiKeysApi.list(),
  })

  const createMutation = useMutation({
    mutationFn: (name: string) => apiKeysApi.create(name),
    onSuccess: ({ token }) => {
      queryClient.invalidateQueries({ queryKey: ['api_keys'] })
      setRevealedToken(token)
      setNewKeyName('')
    },
  })

  const revokeMutation = useMutation({
    mutationFn: (id: string) => apiKeysApi.revoke(id),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['api_keys'] }),
  })

  const handleCreate = () => {
    if (!newKeyName.trim()) return
    createMutation.mutate(newKeyName.trim())
  }

  const handleCopy = () => {
    if (!revealedToken) return
    navigator.clipboard.writeText(revealedToken)
    setCopied(true)
    setTimeout(() => setCopied(false), 2000)
  }

  const handleDialogClose = (open: boolean) => {
    if (!open) {
      setRevealedToken(null)
      setNewKeyName('')
      setCopied(false)
    }
    setCreateOpen(open)
  }

  return (
    <Card>
      <CardHeader className="flex flex-row items-center justify-between">
        <div>
          <CardTitle>API Keys</CardTitle>
          <CardDescription className="mt-1">
            Use these keys to authenticate API requests programmatically.
          </CardDescription>
        </div>
        <Button size="sm" onClick={() => setCreateOpen(true)} disabled={keys.length >= 10}>
          Generate New Key
        </Button>
      </CardHeader>
      <CardContent>
        {isLoading ? (
          <p className="text-sm text-muted-foreground">Loading…</p>
        ) : keys.length === 0 ? (
          <p className="text-sm text-muted-foreground">No API keys yet.</p>
        ) : (
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead>Name</TableHead>
                <TableHead>Key</TableHead>
                <TableHead>Last used</TableHead>
                <TableHead>Created</TableHead>
                <TableHead />
              </TableRow>
            </TableHeader>
            <TableBody>
              {keys.map((key: ApiKey) => (
                <TableRow key={key.id}>
                  <TableCell className="font-medium">{key.name}</TableCell>
                  <TableCell>
                    <code className="text-xs text-muted-foreground">
                      {key.token_prefix}…
                    </code>
                  </TableCell>
                  <TableCell className="text-sm text-muted-foreground">
                    {key.last_used_at
                      ? new Date(key.last_used_at).toLocaleDateString()
                      : <Badge variant="outline">Never</Badge>
                    }
                  </TableCell>
                  <TableCell className="text-sm text-muted-foreground">
                    {new Date(key.created_at).toLocaleDateString()}
                  </TableCell>
                  <TableCell>
                    <Button
                      variant="ghost"
                      size="sm"
                      className="text-destructive hover:text-destructive"
                      onClick={() => revokeMutation.mutate(key.id)}
                      disabled={revokeMutation.isPending}
                    >
                      Revoke
                    </Button>
                  </TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        )}
      </CardContent>

      {/* Create key dialog */}
      <Dialog open={createOpen} onOpenChange={handleDialogClose}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>
              {revealedToken ? 'Save your API key' : 'Generate API Key'}
            </DialogTitle>
          </DialogHeader>

          {revealedToken ? (
            <div className="space-y-4">
              <p className="text-sm text-muted-foreground">
                Copy this key now — it won&apos;t be shown again.
              </p>
              <div className="flex items-center gap-2">
                <code className="flex-1 rounded bg-muted px-3 py-2 text-xs break-all">
                  {revealedToken}
                </code>
                <Button size="sm" variant="outline" onClick={handleCopy}>
                  {copied ? 'Copied!' : 'Copy'}
                </Button>
              </div>
              <DialogFooter>
                <Button onClick={() => handleDialogClose(false)}>Done</Button>
              </DialogFooter>
            </div>
          ) : (
            <div className="space-y-4">
              <div className="space-y-2">
                <Label htmlFor="key-name">Key name</Label>
                <Input
                  id="key-name"
                  placeholder="e.g. CI Pipeline, Local Dev"
                  value={newKeyName}
                  onChange={(e) => setNewKeyName(e.target.value)}
                  onKeyDown={(e) => e.key === 'Enter' && handleCreate()}
                />
              </div>
              <DialogFooter>
                <Button variant="outline" onClick={() => handleDialogClose(false)}>
                  Cancel
                </Button>
                <Button
                  onClick={handleCreate}
                  disabled={!newKeyName.trim() || createMutation.isPending}
                >
                  {createMutation.isPending ? 'Generating…' : 'Generate Key'}
                </Button>
              </DialogFooter>
            </div>
          )}
        </DialogContent>
      </Dialog>
    </Card>
  )
}
```

**Step 2: Check that the frontend builds**

```bash
npm run build 2>&1 | tail -20
```
Expected: Build succeeds with no TypeScript errors.

**Step 3: Commit**

```bash
git add src/pages/app/settings/ProfileTab.tsx \
        src/types/api.ts \
        src/api/apiKeys.ts
git commit -m "feat: add API Keys management card to ProfileTab"
```

---

## Final Verification

**Run the full test suite:**

```bash
bundle exec rspec
```
Expected: All examples pass.

**Manual smoke test (with Rails server running):**

1. Log in via the UI, go to Settings → Profile — verify the "API Keys" card appears
2. Click "Generate New Key", enter a name, click Generate — verify the token is shown with a copy button
3. Click Done — verify the key appears in the table
4. Use the key in a curl request:
   ```bash
   curl -H "Authorization: Bearer <token>" http://localhost:3000/api/v1/profile
   curl -H "X-API-Key: <token>" http://localhost:3000/api/v1/profile
   ```
   Both should return your user profile as JSON.
5. Click Revoke — verify the key disappears from the table and subsequent requests return 401.
