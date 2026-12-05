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
  },
  {
    title: "The evidence that changed my mind",
    category: "thought_leadership",
    body: "I used to recommend {{old_advice}}. Then I saw {{evidence}}. Now I tell people {{new_advice}}.",
    instructions: "Explain why the old advice once made sense. End with when you would still use it.",
    variables: %w[old_advice evidence new_advice],
    position: 10
  },
  {
    title: "How I chose between two good options",
    category: "thought_leadership",
    body: "Choosing between {{option_a}} and {{option_b}} came down to {{deciding_factor}}.",
    instructions: "Walk through one decision. Say what the other option did better and why that wasn't enough.",
    variables: %w[option_a option_b deciding_factor],
    position: 11
  },
  {
    title: "The test that didn't work",
    category: "storytelling",
    body: "We tried {{experiment}} because we expected {{prediction}}. What actually happened: {{result}}.",
    instructions: "Reconstruct the moment you noticed the mismatch. Finish with what you would test next, not a tidy moral.",
    variables: %w[experiment prediction result],
    position: 12
  },
  {
    title: "Before the first yes",
    category: "storytelling",
    body: "Before anyone agreed to {{idea}}, the sticking point was {{objection}}. What finally helped was {{turning_point}}.",
    instructions: "Tell the story from the other person's side. Don't invent dialogue or identify anyone without permission.",
    variables: %w[idea objection turning_point],
    position: 13
  },
  {
    title: "Where does your workaround break?",
    category: "engagement",
    body: "I use {{workaround}} for {{task}}. It works until {{limit}}. What do you do at that point?",
    instructions: "Give readers enough detail to suggest a real alternative. Ask for their experience, not a vote.",
    variables: %w[workaround task limit],
    position: 14
  },
  {
    title: "What would you check first?",
    category: "engagement",
    body: "Suppose {{situation}}. I'd check {{first_check}} first because {{reason}}. Where would you start?",
    instructions: "Frame a situation readers in your field can recognize. Leave room for a different answer.",
    variables: %w[situation first_check reason],
    position: 15
  },
  {
    title: "A checklist for a tricky handoff",
    category: "educational",
    body: "Before handing off {{work}}, I check {{checks}}. The easiest thing to miss is {{pitfall}}.",
    instructions: "Turn the checks into a short list a reader could use today. Explain how to spot the pitfall.",
    variables: %w[work checks pitfall],
    position: 16
  },
  {
    title: "Teach it with one worked example",
    category: "educational",
    body: "Here's how I use {{method}} on {{example}}. The part that usually trips people up is {{hard_step}}.",
    instructions: "Work through the example in order. Spend the most time on the hard step and show how to check the result.",
    variables: %w[method example hard_step],
    position: 17
  },
  {
    title: "From the first click to a useful result",
    category: "product",
    body: "If you need to {{task}}, start with {{first_action}}. You'll know it worked when {{visible_result}}.",
    instructions: "Describe one complete use case. Use the words someone would actually see in the product.",
    variables: %w[task first_action visible_result],
    position: 18
  },
  {
    title: "The feature we left out",
    category: "product",
    body: "We left out {{feature}} so that {{priority}} would work better. The downside is {{tradeoff}}.",
    instructions: "Explain who benefits from the decision and who might prefer another option. Don't promise future changes.",
    variables: %w[feature priority tradeoff],
    position: 19
  },
  {
    title: "Turn a notebook line into a post",
    category: "custom",
    body: "My note says: {{note}}. I wrote it after {{context}}. What I want {{reader}} to take from it is this:",
    instructions: "Keep the voice of the original note. Build one short post around it without adding facts.",
    variables: %w[note context reader],
    position: 20
  },
  {
    title: "Answer the question you keep getting",
    category: "custom",
    body: "A question I keep hearing: {{question}}. My short answer: {{answer}}. One example: {{example}}.",
    instructions: "Write for the person who asked. Keep the example and cut any background they don't need.",
    variables: %w[question answer example],
    position: 21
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
