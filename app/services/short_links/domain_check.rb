# frozen_string_literal: true

module ShortLinks
  # Moves a workspace's domain along: DNS records found, then certificate
  # requested, then issued. Each call does one look and saves what it saw.
  class DomainCheck
    GIVE_UP_AFTER = 48.hours
    WAITING_FOR_OLLI = "DNS is set up. Olli still has to issue the certificate; this finishes on its own."

    def initialize(domain, resolver: Resolv::DNS.new, fly: nil)
      @domain = domain
      @resolver = resolver
      @resolver.timeouts = 3 if @resolver.respond_to?(:timeouts=)
      @fly = fly
    end

    def call
      @domain.status = :pending_dns if @domain.status_failed?
      case @domain.status
      when "pending_dns" then check_dns
      when "pending_certificate" then check_certificate
      end
      @domain.last_checked_at = Time.current
      give_up_if_stale
      @domain.save!
      Hosts.reset! if @domain.status_active?
      @domain
    end

    private

    def check_dns
      problems = []
      problems << "No TXT record #{@domain.txt_name} with #{@domain.verification_token} yet." unless txt_found?
      problems << "#{@domain.hostname} doesn't point at #{ShortLinkDomain::CNAME_TARGET} yet." unless points_at_olli?
      if problems.any?
        @domain.last_error = problems.join(" ")
        return
      end

      @domain.verified_at ||= Time.current
      @domain.status = :pending_certificate
      @domain.last_error = nil
      request_certificate
    end

    def request_certificate
      finish(fly.add(@domain.hostname))
    rescue Fly::Certificates::NotConfigured
      @domain.last_error = WAITING_FOR_OLLI
    rescue Faraday::Error => e
      @domain.last_error = "Couldn't request the certificate yet (#{Social::ErrorMessage.from(e)}). Olli tries again."
    end

    # Reads the certificate, and asks for it if Fly has never been asked.
    def check_certificate
      certificate = begin
        fly.status(@domain.hostname)
      rescue Faraday::ResourceNotFound
        fly.add(@domain.hostname)
      end
      @domain.last_error = nil
      finish(certificate)
    rescue Fly::Certificates::NotConfigured
      @domain.last_error = WAITING_FOR_OLLI
    rescue Faraday::Error => e
      @domain.last_error = "Couldn't read the certificate yet (#{Social::ErrorMessage.from(e)}). Olli tries again."
    end

    def finish(certificate)
      return unless Fly::Certificates.issued?(certificate)

      @domain.status = :active
      @domain.certificate_issued_at ||= Time.current
      @domain.last_error = nil
    end

    # Only missing DNS records give up: a certificate still being issued is
    # Olli's to finish.
    def give_up_if_stale
      return unless @domain.status_pending_dns? && @domain.created_at && @domain.created_at < GIVE_UP_AFTER.ago

      @domain.status = :failed
      @domain.last_error = "Gave up after 48 hours. #{@domain.last_error} Fix the records, then check again."
    end

    def fly
      @fly ||= Fly::Certificates.new
    end

    def txt_found?
      @resolver.getresources(@domain.txt_name, Resolv::DNS::Resource::IN::TXT)
               .any? { |record| record.strings.join.strip == @domain.verification_token }
    rescue Resolv::ResolvError, Resolv::ResolvTimeout
      false
    end

    # A CNAME to the app, or (behind DNS that flattens CNAMEs) the same
    # addresses as the app.
    def points_at_olli?
      cname = @resolver.getresources(@domain.hostname, Resolv::DNS::Resource::IN::CNAME).map { |r| r.name.to_s.downcase.delete_suffix(".") }
      return true if cname.include?(ShortLinkDomain::CNAME_TARGET)

      ours = addresses(ShortLinkDomain::CNAME_TARGET)
      ours.any? && addresses(@domain.hostname).intersect?(ours)
    rescue Resolv::ResolvError, Resolv::ResolvTimeout
      false
    end

    def addresses(name)
      [Resolv::DNS::Resource::IN::A, Resolv::DNS::Resource::IN::AAAA].flat_map do |type|
        @resolver.getresources(name, type).map { |record| record.address.to_s }
      end.to_set
    end
  end
end
