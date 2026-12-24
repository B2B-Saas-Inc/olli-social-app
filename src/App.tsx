import { lazy, Suspense } from 'react'
import { Routes, Route, Navigate, useLocation } from 'react-router-dom'
import { useAuth } from '@/hooks/useAuth'
import { AppLayout } from '@/components/layout/AppLayout'
import { ProtectedRoute } from '@/components/auth/ProtectedRoute'
import { SuperadminRoute } from '@/components/auth/SuperadminRoute'
import { FlaggedRoute } from '@/components/auth/FlaggedRoute'
import { LinkedWorkspace } from '@/components/layout/LinkedWorkspace'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { RouteErrorBoundary } from '@/components/shared/ErrorBoundary'

// Lazy-loaded pages
const LoginPage = lazy(() => import('@/pages/auth/LoginPage'))
const SignupPage = lazy(() => import('@/pages/auth/SignupPage'))
const ForgotPasswordPage = lazy(() => import('@/pages/auth/ForgotPasswordPage'))
const ResetPasswordPage = lazy(() => import('@/pages/auth/ResetPasswordPage'))
const ConfirmEmailPage = lazy(() => import('@/pages/auth/ConfirmEmailPage'))
const AuthCallbackPage = lazy(() => import('@/pages/auth/AuthCallbackPage'))
const OnboardingPage = lazy(() => import('@/pages/onboarding/OnboardingPage'))
const DashboardPage = lazy(() => import('@/pages/app/dashboard/DashboardPage'))
const CampaignsPage = lazy(() => import('@/pages/app/campaigns/CampaignsPage'))
const CampaignDetailPage = lazy(() => import('@/pages/app/campaigns/CampaignDetailPage'))
const ComposePage = lazy(() => import('@/pages/app/compose/ComposePage'))
const DraftsPage = lazy(() => import('@/pages/app/drafts/DraftsPage'))
const ApprovalsPage = lazy(() => import('@/pages/app/approvals/ApprovalsPage'))
const CalendarPage = lazy(() => import('@/pages/app/calendar/CalendarPage'))
const LibraryPage = lazy(() => import('@/pages/app/library/LibraryPage'))
const FeedPage = lazy(() => import('@/pages/app/feed/FeedPage'))
const CommentCampaignsPage = lazy(() => import('@/pages/app/comment-campaigns/CommentCampaignsPage'))
const AutomationsPage = lazy(() => import('@/pages/app/automations/AutomationsPage'))
const GoalsPage = lazy(() => import('@/pages/app/goals/GoalsPage'))
const StudioPage = lazy(() => import('@/pages/app/studio/StudioPage'))
const LinkInBioPage = lazy(() => import('@/pages/app/bio/LinkInBioPage'))
const StudioTemplatePage = lazy(() => import('@/pages/app/studio/StudioTemplatePage'))
const AnalyticsPage = lazy(() => import('@/pages/app/analytics/AnalyticsPage'))
const AmplificationPage = lazy(() => import('@/pages/app/amplification/AmplificationPage'))
const LeaderboardPage = lazy(() => import('@/pages/app/leaderboard/LeaderboardPage'))
const ProspectingPage = lazy(() => import('@/pages/app/prospecting/ProspectingPage'))
const ReferralsPage = lazy(() => import('@/pages/app/referrals/ReferralsPage'))
const SettingsPage = lazy(() => import('@/pages/app/settings/SettingsPage'))
const SupportPage = lazy(() => import('@/pages/app/support/SupportPage'))
const SuperadminLayout = lazy(() => import('@/pages/superadmin/SuperadminLayout'))
const SuperadminDashboard = lazy(() => import('@/pages/superadmin/SuperadminDashboard'))
const WorkspacesAdminPage = lazy(() => import('@/pages/superadmin/WorkspacesAdminPage'))
const WorkspaceDetailPage = lazy(() => import('@/pages/superadmin/WorkspaceDetailPage'))
const UsersAdminPage = lazy(() => import('@/pages/superadmin/UsersAdminPage'))
const UserDetailPage = lazy(() => import('@/pages/superadmin/UserDetailPage'))
// SupportQueuePage removed — support is now handled by PostHog
const AdminNotificationsPage = lazy(() => import('@/pages/superadmin/AdminNotificationsPage'))
const AIDashboardPage = lazy(() => import('@/pages/superadmin/AIDashboardPage'))
const AIConfigPage = lazy(() => import('@/pages/superadmin/AIConfigPage'))
const FeatureFlagsPage = lazy(() => import('@/pages/superadmin/FeatureFlagsPage'))
const PlansAdminPage = lazy(() => import('@/pages/superadmin/PlansAdminPage'))
const InvitationAcceptPage = lazy(() => import('@/pages/InvitationAcceptPage'))
const AuthorizeAgentPage = lazy(() => import('@/pages/oauth/AuthorizeAgentPage'))

// Phase 5: New lazy-loaded pages
const InboxPage = lazy(() => import('@/pages/app/inbox/InboxPage'))
const IncentivesPage = lazy(() => import('@/pages/app/incentives/IncentivesPage'))
const TrackedProfilesPage = lazy(() => import('@/pages/app/influencer/TrackedProfilesPage'))
const HelpPage = lazy(() => import('@/pages/app/help/HelpPage'))
const PostPreviewPage = lazy(() => import('@/pages/public/PostPreviewPage'))

function AppSuspense({ children }: { children: React.ReactNode }) {
  return <Suspense fallback={<LoadingSpinner />}>{children}</Suspense>
}

// Ensures PostHog identify runs on every route, including /superadmin
function PostHogIdentifier() {
  useAuth()
  return null
}

export default function App() {
  return (
    <>
      <PostHogIdentifier />
      {/* Catches what the layout boundaries cannot: pages without a layout, and the layouts themselves */}
      <RouteErrorBoundary>
    <Routes>
          {/* Auth routes */}
          <Route path="/login" element={<AppSuspense><LoginPage /></AppSuspense>} />
          <Route path="/signup" element={<AppSuspense><SignupPage /></AppSuspense>} />
          <Route path="/forgot-password" element={<AppSuspense><ForgotPasswordPage /></AppSuspense>} />
          <Route path="/reset-password" element={<AppSuspense><ResetPasswordPage /></AppSuspense>} />
          {/* Linked from AuthMailer; emails already sent carry these paths */}
          <Route path="/auth/confirm" element={<AppSuspense><ConfirmEmailPage /></AppSuspense>} />
          <Route path="/auth/reset-password" element={<AppSuspense><ResetPasswordPage /></AppSuspense>} />
          <Route path="/auth/callback" element={<AppSuspense><AuthCallbackPage /></AppSuspense>} />

          {/* A post shared for review: public, no sign-in needed */}
          <Route path="/p/:token" element={<AppSuspense><PostPreviewPage /></AppSuspense>} />

          {/* Invitation acceptance */}
          <Route path="/invitations/:token/accept" element={<AppSuspense><InvitationAcceptPage /></AppSuspense>} />
          {/* An AI assistant asking for access; signs the person in itself, keeping the request */}
          <Route path="/oauth/authorize" element={<AppSuspense><AuthorizeAgentPage /></AppSuspense>} />

          {/* Onboarding */}
          <Route path="/onboarding" element={
            <ProtectedRoute><AppSuspense><OnboardingPage /></AppSuspense></ProtectedRoute>
          } />

          {/* App routes — workspace resolved from store, not URL */}
          <Route path="/" element={
            <ProtectedRoute><LinkedWorkspace><AppLayout /></LinkedWorkspace></ProtectedRoute>
          }>
            <Route index element={<AppSuspense><DashboardPage /></AppSuspense>} />
            <Route path="dashboard" element={<AppSuspense><DashboardPage /></AppSuspense>} />
            <Route path="campaigns" element={<AppSuspense><CampaignsPage /></AppSuspense>} />
            <Route path="campaigns/:campaignId" element={<AppSuspense><CampaignDetailPage /></AppSuspense>} />
            <Route path="compose" element={<AppSuspense><ComposePage /></AppSuspense>} />
            <Route path="drafts" element={<AppSuspense><DraftsPage /></AppSuspense>} />
            <Route path="approvals" element={<AppSuspense><ApprovalsPage /></AppSuspense>} />
            <Route path="calendar" element={<AppSuspense><CalendarPage /></AppSuspense>} />
            {/* Notification links (Slack, email, the bell) name one event or post */}
            <Route path="calendar/:eventId" element={<AppSuspense><CalendarPage /></AppSuspense>} />
            <Route path="feed" element={
              <FlaggedRoute flag="feed"><AppSuspense><FeedPage /></AppSuspense></FlaggedRoute>
            } />
            <Route path="automations" element={
              <FlaggedRoute flag="automations"><AppSuspense><AutomationsPage /></AppSuspense></FlaggedRoute>
            } />
            <Route path="comment-campaigns" element={
              <FlaggedRoute flag="comment_campaigns"><AppSuspense><CommentCampaignsPage /></AppSuspense></FlaggedRoute>
            } />
            <Route path="goals" element={
              <FlaggedRoute flag="goals"><AppSuspense><GoalsPage /></AppSuspense></FlaggedRoute>
            } />
            <Route path="library" element={<AppSuspense><LibraryPage /></AppSuspense>} />
            <Route path="studio" element={
              <FlaggedRoute flag="studio"><AppSuspense><StudioPage /></AppSuspense></FlaggedRoute>
            } />
            <Route path="studio/:templateId" element={
              <FlaggedRoute flag="studio"><AppSuspense><StudioTemplatePage /></AppSuspense></FlaggedRoute>
            } />
            <Route path="link-in-bio" element={
              <FlaggedRoute flag="link_in_bio"><AppSuspense><LinkInBioPage /></AppSuspense></FlaggedRoute>
            } />
            <Route path="analytics" element={
              <FlaggedRoute flag="analytics"><AppSuspense><AnalyticsPage /></AppSuspense></FlaggedRoute>
            } />
            <Route path="amplification" element={
              <FlaggedRoute flag="amplify"><AppSuspense><AmplificationPage /></AppSuspense></FlaggedRoute>
            } />
            <Route path="amplification/:postId" element={
              <FlaggedRoute flag="amplify"><AppSuspense><AmplificationPage /></AppSuspense></FlaggedRoute>
            } />
            <Route path="leaderboard" element={
              <FlaggedRoute flag="leaderboard"><AppSuspense><LeaderboardPage /></AppSuspense></FlaggedRoute>
            } />
            <Route path="prospecting" element={
              <FlaggedRoute flag="prospecting"><AppSuspense><ProspectingPage /></AppSuspense></FlaggedRoute>
            } />
            <Route path="team" element={<Navigate to="settings?tab=team" replace />} />
            <Route path="referrals" element={
              <FlaggedRoute flag="referrals"><AppSuspense><ReferralsPage /></AppSuspense></FlaggedRoute>
            } />
            <Route path="settings" element={<AppSuspense><SettingsPage /></AppSuspense>} />
            <Route path="support" element={<AppSuspense><SupportPage /></AppSuspense>} />

            {/* Phase 5: New routes */}
            <Route path="inbox" element={
              <FlaggedRoute flag="social_inbox"><AppSuspense><InboxPage /></AppSuspense></FlaggedRoute>
            } />
            <Route path="incentives" element={
              <FlaggedRoute flag="incentives"><AppSuspense><IncentivesPage /></AppSuspense></FlaggedRoute>
            } />
            <Route path="partnerships" element={
              <FlaggedRoute flag="partnerships"><AppSuspense><TrackedProfilesPage /></AppSuspense></FlaggedRoute>
            } />
            {/* Legacy /influencer redirect to /partnerships */}
            <Route path="influencer" element={<Navigate to="/partnerships" replace />} />
            <Route path="help" element={<AppSuspense><HelpPage /></AppSuspense>} />
            {/* Stripe returns, emails and Slack messages link here */}
            <Route path="billing" element={<BillingRedirect />} />
          </Route>

          {/* Legacy redirects — preserve bookmarks */}
          <Route path="/app" element={<Navigate to="/" replace />} />
          <Route path="/app/:workspaceSlug/*" element={<LegacyRedirect />} />

          {/* Superadmin */}
          <Route path="/superadmin" element={
            <SuperadminRoute><AppSuspense><SuperadminLayout /></AppSuspense></SuperadminRoute>
          }>
            <Route index element={<AppSuspense><SuperadminDashboard /></AppSuspense>} />
            <Route path="workspaces" element={<AppSuspense><WorkspacesAdminPage /></AppSuspense>} />
            <Route path="workspaces/:id" element={<AppSuspense><WorkspaceDetailPage /></AppSuspense>} />
            <Route path="users" element={<AppSuspense><UsersAdminPage /></AppSuspense>} />
            <Route path="users/:id" element={<AppSuspense><UserDetailPage /></AppSuspense>} />
            <Route path="plans" element={<AppSuspense><PlansAdminPage /></AppSuspense>} />
            <Route path="notifications" element={<AppSuspense><AdminNotificationsPage /></AppSuspense>} />
            <Route path="ai-dashboard" element={<AppSuspense><AIDashboardPage /></AppSuspense>} />
            <Route path="ai-config" element={<AppSuspense><AIConfigPage /></AppSuspense>} />
            <Route path="feature-flags" element={<AppSuspense><FeatureFlagsPage /></AppSuspense>} />
          </Route>

          {/* Fallback */}
          <Route path="*" element={<Navigate to="/login" replace />} />
        </Routes>
      </RouteErrorBoundary>
    </>
  )
}

// Keeps the query, such as Stripe's ?status=success.
function BillingRedirect() {
  const params = new URLSearchParams(useLocation().search)
  params.set('tab', 'billing')
  return <Navigate to={`/settings?${params}`} replace />
}

// Redirects /app/:workspaceSlug/campaigns -> /campaigns etc.
function LegacyRedirect() {
  const rest = window.location.pathname.replace(/^\/app\/[^/]+\/?/, '')
  return <Navigate to={`/${rest}${window.location.search}`} replace />
}
