import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { PageHeader } from '@/components/shared/PageHeader'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import {
  BookOpen, Video, MessageCircle, ChevronDown, ChevronUp,
  Search, ExternalLink, HelpCircle,
} from 'lucide-react'
import { cn } from '@/lib/utils'

interface FAQItem {
  question: string
  answer: string
}

const FAQ_ITEMS: FAQItem[] = [
  {
    question: 'How do I connect my LinkedIn account?',
    answer:
      'Navigate to Settings > Integrations and click "Connect LinkedIn". You will be redirected to LinkedIn to authorize Olli to access your account. Once connected, you can manage your posts, messages, and analytics directly from Olli.',
  },
  {
    question: 'What is a campaign and how do I create one?',
    answer:
      'Campaigns are organized initiatives for your social content. Go to the Campaigns page and click "Create Campaign". You can set a title, description, target audience (ICPs), associated industries, and assign team members to collaborate.',
  },
  {
    question: 'How does AI content generation work?',
    answer:
      'Olli uses AI to help you create, improve, and analyze social media content. From the Compose page, click "AI Assist" to generate posts, improve existing content, create variations, or get hashtag suggestions. Your usage is tracked per workspace plan.',
  },
  {
    question: 'How do I invite team members?',
    answer:
      'Go to Settings > Members and click "Invite Member". Enter their email address and select a role (admin or member). They will receive an email invitation to join your workspace.',
  },
  {
    question: 'What are the different workspace roles?',
    answer:
      'Admin: Full access including settings, billing, and member management. Member: Can create and manage content, campaigns, and drafts. Influencer: Limited access focused on content creation and amplification. VIP: Special access for key stakeholders.',
  },
  {
    question: 'How does the leaderboard work?',
    answer:
      'The leaderboard ranks workspace members based on their activity score, which includes content creation, publishing, and amplification participation. Scores are calculated monthly and can be filtered by different time periods.',
  },
  {
    question: 'Can I schedule posts for later?',
    answer:
      'Yes! When composing a post, click "Schedule" instead of "Save as Draft". Select your desired date and time, and the post will be published automatically. You can manage all scheduled posts from the Calendar page.',
  },
  {
    question: 'How do I upgrade my plan?',
    answer:
      'Go to Settings > Billing or the Billing page from the sidebar. You can compare plan features and click "Upgrade" to switch to a higher tier. Billing is managed through Stripe for secure payment processing.',
  },
]

const QUICK_LINKS = [
  {
    title: 'Documentation',
    description: 'Browse our comprehensive guides and tutorials',
    icon: BookOpen,
    href: 'https://docs.ollisocial.com',
  },
  {
    title: 'Video Tutorials',
    description: 'Watch step-by-step video walkthroughs',
    icon: Video,
    href: 'https://ollisocial.com/tutorials',
  },
  {
    title: 'Contact Support',
    description: 'Get in touch with our support team',
    icon: MessageCircle,
    href: '/support',
    internal: true,
  },
]

function FAQAccordion({ items }: { items: FAQItem[] }) {
  const [openIndex, setOpenIndex] = useState<number | null>(null)

  return (
    <div className="space-y-2">
      {items.map((item, index) => (
        <div key={index} className="rounded-lg border bg-surface-raised">
          <button
            onClick={() => setOpenIndex(openIndex === index ? null : index)}
            className="flex w-full items-center justify-between px-4 py-3 text-left"
          >
            <span className="text-sm font-medium text-foreground">{item.question}</span>
            {openIndex === index ? (
              <ChevronUp className="h-4 w-4 text-muted-foreground flex-shrink-0" />
            ) : (
              <ChevronDown className="h-4 w-4 text-muted-foreground flex-shrink-0" />
            )}
          </button>
          <div
            className={cn(
              'overflow-hidden transition-all duration-200',
              openIndex === index ? 'max-h-96' : 'max-h-0'
            )}
          >
            <p className="px-4 pb-3 text-sm text-muted-foreground">{item.answer}</p>
          </div>
        </div>
      ))}
    </div>
  )
}

export default function HelpPage() {
  const navigate = useNavigate()
  const [searchQuery, setSearchQuery] = useState('')

  const filteredFAQs = searchQuery
    ? FAQ_ITEMS.filter(
        (item) =>
          item.question.toLowerCase().includes(searchQuery.toLowerCase()) ||
          item.answer.toLowerCase().includes(searchQuery.toLowerCase())
      )
    : FAQ_ITEMS

  return (
    <div>
      <PageHeader
        title="Help & Support"
        description="Find answers, tutorials, and contact our support team"
        action={
          <Button onClick={() => navigate('/support')}>
            Open Support Ticket
          </Button>
        }
      />

      {/* Search Bar */}
      <div className="relative mb-8 max-w-lg">
        <Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" />
        <Input
          placeholder="Search help articles..."
          value={searchQuery}
          onChange={(e) => setSearchQuery(e.target.value)}
          className="pl-9"
        />
      </div>

      {/* Quick Links */}
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-3 mb-8">
        {QUICK_LINKS.map((link) => (
          <Card
            key={link.title}
            className="cursor-pointer hover:shadow-md transition-shadow"
            onClick={() => {
              if (link.internal) {
                navigate(link.href)
              } else {
                window.open(link.href, '_blank', 'noopener,noreferrer')
              }
            }}
          >
            <CardHeader className="pb-2">
              <div className="flex items-center gap-3">
                <div className="flex h-10 w-10 items-center justify-center rounded-lg bg-primary/10">
                  <link.icon className="h-5 w-5 text-primary" />
                </div>
                <div className="flex items-center gap-1">
                  <CardTitle className="text-sm font-medium">{link.title}</CardTitle>
                  {!link.internal && (
                    <ExternalLink className="h-3 w-3 text-muted-foreground" />
                  )}
                </div>
              </div>
            </CardHeader>
            <CardContent>
              <p className="text-xs text-muted-foreground">{link.description}</p>
            </CardContent>
          </Card>
        ))}
      </div>

      {/* FAQ Section */}
      <div className="mb-8">
        <h2 className="text-lg font-semibold text-foreground mb-4">Frequently Asked Questions</h2>
        {filteredFAQs.length === 0 ? (
          <div className="flex flex-col items-center py-12 text-center">
            <HelpCircle className="h-10 w-10 text-muted-foreground mb-3" />
            <p className="text-sm font-medium text-foreground">No results found</p>
            <p className="text-xs text-muted-foreground mt-1">
              Try a different search term or contact support for help
            </p>
          </div>
        ) : (
          <FAQAccordion items={filteredFAQs} />
        )}
      </div>
    </div>
  )
}
