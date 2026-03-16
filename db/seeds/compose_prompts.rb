# frozen_string_literal: true

puts "  Seeding system compose prompts..."

system_prompts = [
  {
    title: "Thought Leadership Hook",
    category: "thought_leadership",
    body: "What's one thing most {{industry}} leaders get wrong about {{topic}}? Here's what I've learned...",
    instructions: "Open with a bold, counterintuitive claim that challenges conventional wisdom in the target industry. Follow up with a personal insight or lesson learned. Keep the tone confident but approachable.",
    variables: %w[industry topic],
    position: 0
  },
  {
    title: "Personal Story Framework",
    category: "storytelling",
    body: "3 years ago I was {{situation}}. Today {{outcome}}. Here's what changed everything...",
    instructions: "Use a classic before/after transformation arc. Start with a relatable struggle, then reveal the turning point and outcome. Make it personal and authentic to build trust with the audience.",
    variables: %w[situation outcome],
    position: 1
  },
  {
    title: "Engagement Question",
    category: "engagement",
    body: "Hot take: {{bold_opinion}}. Agree or disagree? Tell me why below.",
    instructions: "Lead with a polarizing but professional opinion to spark debate. The goal is to maximize comments and discussion. Keep the take relevant to the audience's industry or role.",
    variables: %w[bold_opinion],
    position: 2
  },
  {
    title: "Educational Breakdown",
    category: "educational",
    body: "{{topic}} explained in 5 bullet points for {{audience}}...",
    instructions: "Break down a complex topic into five concise, digestible bullet points tailored to the specified audience's knowledge level. Use clear language and avoid jargon unless the audience expects it.",
    variables: %w[topic audience],
    position: 3
  },
  {
    title: "Contrarian Take",
    category: "thought_leadership",
    body: "Everyone says {{common_advice}}. I disagree. Here's why...",
    instructions: "Challenge widely accepted advice with a well-reasoned alternative perspective. Support the contrarian view with evidence or personal experience. Aim to make the reader reconsider their assumptions.",
    variables: %w[common_advice],
    position: 4
  },
  {
    title: "Behind the Scenes",
    category: "storytelling",
    body: "What nobody tells you about {{process_or_role}}...",
    instructions: "Pull back the curtain on a process, role, or experience that most people only see from the outside. Share honest, specific details that humanize the work and build authenticity.",
    variables: %w[process_or_role],
    position: 5
  },
  {
    title: "Product Announcement",
    category: "product",
    body: "We just launched {{feature}}. Here's why we built it and what it means for {{target_audience}}...",
    instructions: "Announce a new feature or product with emphasis on the problem it solves and the value it delivers. Lead with the why, not the what. Connect the launch to a broader industry trend or customer pain point.",
    variables: %w[feature target_audience],
    position: 6
  },
  {
    title: "Myth Busting",
    category: "educational",
    body: "3 myths about {{topic}} that are holding {{audience}} back...",
    instructions: "Identify three common misconceptions and debunk each one with a clear, concise explanation. Position the reader as someone who will gain an advantage by knowing the truth. Keep the tone helpful, not condescending.",
    variables: %w[topic audience],
    position: 7
  },
  {
    title: "Micro Lesson",
    category: "educational",
    body: "The fastest way to improve your {{skill}}: a thread...",
    instructions: "Deliver a focused, actionable mini-lesson on a specific skill. Structure the content as a series of short, numbered steps or tips. Each point should be immediately applicable and easy to understand.",
    variables: %w[skill],
    position: 8
  },
  {
    title: "Humble Win",
    category: "storytelling",
    body: "Last {{timeframe}} our team accomplished {{achievement}}. What we learned...",
    instructions: "Celebrate a team achievement while keeping the tone grounded and reflective. Focus on the lessons learned rather than just the outcome. Credit the team and share one or two takeaways others can apply.",
    variables: %w[timeframe achievement],
    position: 9
  }
]

system_prompts.each do |attrs|
  ComposePrompt.find_or_create_by!(title: attrs[:title], is_system: true) do |prompt|
    prompt.assign_attributes(
      workspace_id: nil,
      campaign_id: nil,
      category: attrs[:category],
      body: attrs[:body],
      instructions: attrs[:instructions],
      variables: attrs[:variables],
      is_system: true,
      position: attrs[:position]
    )
  end
end

puts "  Created #{ComposePrompt.system_prompts.count} system compose prompts"
