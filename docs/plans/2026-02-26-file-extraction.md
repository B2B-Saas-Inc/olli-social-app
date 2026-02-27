# File Extraction Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Extract all Rails source files embedded in `.txt` dump files into the project directory structure.

**Architecture:** A Ruby script parses each `.txt` file for `=== FILE: path ===` ... `=== END FILE ===` blocks and writes each file to its declared relative path. The models file is empty (0 bytes) and must be addressed separately.

**Tech Stack:** Ruby (stdlib only — FileUtils, File)

---

### Task 1: Write the extraction script

**Files:**
- Create: `extract.rb`

**Step 1: Write the script**

```ruby
#!/usr/bin/env ruby
# frozen_string_literal: true

require "fileutils"

ROOT = __dir__
PATTERN = /=== FILE: (.+?) ===\n(.*?)=== END FILE ===/m

total = 0

Dir.glob(File.join(ROOT, "*.txt")).sort.each do |txt_path|
  filename = File.basename(txt_path)
  content  = File.read(txt_path)
  matches  = content.scan(PATTERN)

  if matches.empty?
    warn "WARNING: No files found in #{filename}"
    next
  end

  matches.each do |rel_path, file_content|
    rel_path   = rel_path.strip
    abs_path   = File.join(ROOT, rel_path)
    dir        = File.dirname(abs_path)

    FileUtils.mkdir_p(dir)
    File.write(abs_path, file_content)
    puts "  #{rel_path}"
    total += 1
  end

  puts "--- #{filename}: #{matches.size} files extracted"
end

puts "\nDone. #{total} files written."
```

**Step 2: Run the script**

```bash
cd /Users/ejwhite/Documents/coding/olli-v2
ruby extract.rb
```

Expected output: ~50+ files listed across 5 text files, with a WARNING for `ollie-api-models.txt`.

---

### Task 2: Verify key files were created

**Step 1: Spot-check expected files exist**

```bash
ls app/controllers/application_controller.rb \
   app/controllers/api/v1/base_controller.rb \
   config/initializers/devise.rb \
   db/seeds.rb \
   app/services/workspace_service.rb \
   app/policies/application_policy.rb \
   app/serializers/user_serializer.rb
```

Expected: all 7 files listed without errors.

**Step 2: Check directory tree**

```bash
find app config db bin -type f | sort
```

Review the output — ensure `app/controllers/`, `app/jobs/`, `app/services/`, `app/policies/`, `app/serializers/`, `config/environments/`, `config/initializers/`, `db/migrate/` all have files.

**Step 3: Confirm migration count**

```bash
ls db/migrate/ | wc -l
```

Expected: 43 (migrations 000001–000043).

---

### Task 3: Address the empty models file

The `ollie-api-models.txt` file is **0 bytes**. The app has models referenced throughout (User, Workspace, WorkspaceMembership, Campaign, Draft, etc.) but none were provided in the dump.

**Step 1: Check if any model files were somehow extracted elsewhere**

```bash
find app/models -type f 2>/dev/null | sort
```

**Step 2: If app/models/ is empty or missing, create stubs for the core models**

The models need to be created. From the migrations and services, the full model list is:

- User, JwtDenylist, OauthToken, EmailConfirmationToken
- Workspace, WorkspaceMembership, WorkspaceInvitation
- Team, TeamMembership
- SubscriptionPlan, WorkspaceSubscription, Invoice, BillingEvent, FeatureUsage, UsageQuota
- Campaign, CampaignAssignment, CampaignIcp, CampaignIndustry
- Draft, Asset, CalendarEvent, AmplificationPost, AmplificationParticipant
- Integration, PixelConfig, PageView, VisitorSession
- AiUsageLog, Notification, OnboardingState, ChecklistItem
- Referral, Icp, Industry, Product
- SupportTicket, SupportTicketMessage, DomainVerification

Request the missing models from the user or create stubs until they are provided.

---

### Task 4: Commit the extracted files

**Step 1: Initialize git if needed**

```bash
cd /Users/ejwhite/Documents/coding/olli-v2
git init
```

**Step 2: Stage extracted files (exclude text dumps and extract script)**

```bash
git add app/ config/ db/ bin/ CLAUDE.md docs/
```

**Step 3: Commit**

```bash
git commit -m "chore: extract Rails app source from text dumps"
```

---

### Task 5: Clean up

**Step 1: Delete the extraction script and text dumps once verified**

```bash
rm extract.rb
rm *.txt
```

**Step 2: Final commit**

```bash
git add -A
git commit -m "chore: remove extraction artifacts"
```
