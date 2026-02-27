class FeatureFlagService
class << self
def enabled?(flag_name, workspace: nil, user: nil)
if workspace
Flipper.enabled?(flag_name, workspace)
elsif user
Flipper.enabled?(flag_name, user)
else
Flipper.enabled?(flag_name)
end
rescue => e
Rails.logger.warn("Feature flag check failed for '#{flag_name}': #{e.message}")
false
end

def flags_for(workspace:, user:)  
  all_features = Flipper.features.map(&:name)

  all_features.each_with_object({}) do |flag_name, hash|  
    hash[flag_name] = Flipper.enabled?(flag_name, workspace) ||  
                      Flipper.enabled?(flag_name, user) ||  
                      Flipper.enabled?(flag_name)  
  end  
rescue => e  
  Rails.logger.warn("Feature flags fetch failed: #{e.message}")  
  {}  
end  
end
end

