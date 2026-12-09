# frozen_string_literal: true

module Api
  module V1
    # The workspace's Link in bio page: made once, edited by admins, seen with its
    # numbers by every member. Behind the link_in_bio module flag.
    class BioPagesController < BaseController
      require_module :link_in_bio

      before_action :set_page, except: %i[show create handle_check]

      # GET /v1/workspaces/:workspace_id/bio_page
      # data is null until the page is made. suggestion is a handle that is free now.
      def show
        page = current_page
        authorize page || BioPage.new(workspace: current_workspace), :show?
        render json: { data: page && ::BioPages::Presenter.new(page, admin: current_membership&.role_admin? == true).as_json,
                       domain: ::BioPages::Config.domain, suggestion: page ? nil : suggestion }
      end

      # POST /v1/workspaces/:workspace_id/bio_page { handle:, display_name: }
      def create
        page = current_workspace.bio_pages.build(page_params.merge(status: "draft"))
        page.theme = starting_theme
        authorize page
        return render_error("This workspace already has a page.", status: :conflict) if current_page

        page.display_name = current_workspace.name if page.display_name.blank?
        page.save!
        render json: { data: ::BioPages::Presenter.new(page, admin: true).as_json }, status: :created
      end

      # PATCH /v1/workspaces/:workspace_id/bio_page
      def update
        authorize @page
        return render_error("This page was turned off by Olli.", code: "PAGE_DISABLED", status: :forbidden) if @page.status_disabled?

        attributes = page_params
        attributes[:theme] = @page.theme.merge(theme_params) if params.key?(:theme)
        attributes[:settings] = @page.settings.merge("noindex" => ActiveModel::Type::Boolean.new.cast(params[:noindex])) if params.key?(:noindex)
        return unless form_settings(attributes)
        return unless domain_allowed?(attributes)
        return unless publishable?(attributes)

        @page.update!(attributes)
        # Saving the page repairs any link that has no short link yet, so it shows.
        ::BioPages::LinkSync.new(@page).call
        forget_caches
        render json: { data: ::BioPages::Presenter.new(@page.reload, admin: true).as_json }
      end

      # GET /v1/workspaces/:workspace_id/bio_page/handle_check?handle=
      def handle_check
        authorize current_page || BioPage.new(workspace: current_workspace), :handle_check?
        handle = ::BioPages::Handles.normalize(params[:handle])
        problem = ::BioPages::Handles.problem(handle, page: current_page)
        render json: { data: { handle: handle, available: problem.nil?, message: problem } }
      end

      # GET /v1/workspaces/:workspace_id/bio_page/analytics?days=30
      def analytics
        authorize @page, :analytics?
        days = ::BioPages::Analytics.allowed_days(current_workspace, params[:days])
        data = ::BioPages::Analytics.new(@page, days: days).as_json
        render json: { data: data.merge(limit_days: ::BioPages::Access.analytics_days(current_workspace)) }
      end

      # GET /v1/workspaces/:workspace_id/bio_page/profiles
      # The social accounts this member can post to, as profile links to put on the page.
      def profiles
        authorize @page, :show?
        render json: { data: ::BioPages::Profiles.new(workspace: current_workspace, user: current_user).call }
      end

      private

      def current_page
        @current_page ||= current_workspace.bio_pages.where(workspace_membership_id: nil).first
      end

      def set_page
        @page = current_page
        return if @page

        authorize BioPage.new(workspace: current_workspace), :show?
        render_error("Make your page first.", status: :not_found, code: "NO_PAGE")
      end

      def page_params
        params.permit(:handle, :display_name, :bio, :avatar_asset_id, :short_link_domain_id, :status).to_h.symbolize_keys.tap do |attrs|
          attrs.delete(:status) unless %w[draft published].include?(attrs[:status])
          attrs[:avatar_asset_id] = valid_avatar(attrs[:avatar_asset_id]) if attrs.key?(:avatar_asset_id)
          attrs[:short_link_domain_id] = attrs[:short_link_domain_id].presence if attrs.key?(:short_link_domain_id)
        end
      end

      # The sign-up form's settings go in the page's settings. False once an
      # error has been rendered, for a webhook address that can't be used.
      def form_settings(attributes)
        return true unless params.key?(:form)

        input = params.require(:form).permit(:enabled, :heading, :message, :button, :thanks, :webhook_url, :rotate_secret)
        settings, problem = ::BioPages::SignupForm.merge(attributes[:settings] || @page.settings, input)
        return render_error(problem, code: "INVALID_WEBHOOK") && false if problem

        attributes[:settings] = settings
        true
      end

      def theme_params
        params.require(:theme).permit(:preset, :shape, :button_style, :icon_style, :show_logo).to_h
      end

      # A new page starts in the company's brand if it has one, with its logo.
      def starting_theme
        preset = ::BrandKit.new(current_workspace).to_h["configured"] ? ::BioPages::Themes::BRAND : ::BioPages::Themes::DEFAULT
        { "preset" => preset, "shape" => "rounded", "button_style" => ::BioPages::Themes::DEFAULT_BUTTON_STYLE,
          "icon_style" => ::BioPages::Icons::DEFAULT_STYLE, "show_logo" => true }
      end

      # Only an image asset of this workspace can be the avatar.
      def valid_avatar(id)
        return if id.blank?

        current_workspace.assets.where(id: id).first&.id
      end

      # A custom domain needs the Team plan, and must be one of the workspace's own.
      def domain_allowed?(attributes)
        return true unless attributes.key?(:short_link_domain_id) && attributes[:short_link_domain_id].present?

        unless ::BioPages::Access.custom_domain?(current_workspace)
          render json: { error: { code: "plan_limit", message: ::BioPages::Access::DOMAIN_MESSAGE,
                                  details: { feature: "branded_short_links", upgrade_url: "/billing" } } }, status: :payment_required
          return false
        end
        return true if current_workspace.short_link_domains.exists?(id: attributes[:short_link_domain_id], status: "active", purpose: "bio_page")

        render_error("That domain is not active for this workspace.", code: "INVALID_DOMAIN")
        false
      end

      # A page goes live only when its address works and a free page's owner has confirmed their email.
      def publishable?(attributes)
        return true unless attributes[:status] == "published" && !@page.status_published?

        return true if current_user.confirmed? || !::BioPages::Access.footer_required?(current_workspace)

        render_error("Confirm your email address before you publish your page.", code: "EMAIL_UNCONFIRMED")
        false
      end

      def forget_caches
        PublicBioPagesController.forget_all
        ShortLinkRedirectsController.forget_all
        ::BioPages::Hosts.reset!
      end

      def suggestion
        base = ::BioPages::Handles.normalize(current_workspace.slug.presence || current_workspace.name).gsub(/[^a-z0-9_-]/, "-").squeeze("-")
        base = base.gsub(/\A[-_]+|[-_]+\z/, "")
        candidates = [base, "#{base}-co", "#{base}-hq", "#{base}#{SecureRandom.random_number(90) + 10}"]
        candidates.find { |handle| ::BioPages::Handles.problem(handle).nil? }
      end
    end
  end
end
