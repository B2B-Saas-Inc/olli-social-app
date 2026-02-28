module Api
module V1
class AssetsController < BaseController
before_action :set_asset, only: [:show, :update, :destroy]

  # GET /api/v1/workspaces/:workspace_id/assets  
  def index  
    assets = current_workspace.assets.includes(:uploader)

    assets = assets.by_type(params[:type]) if params[:type].present?  
    assets = assets.by_tag(params[:tag]) if params[:tag].present?  
    assets = assets.search_by_name(params[:q]) if params[:q].present?

    assets = assets.order(created_at: :desc)

    render_paginated(assets, AssetSerializer)  
  end

  # GET /api/v1/workspaces/:workspace_id/assets/:id  
  def show  
    authorize @asset  
    render_resource(@asset, AssetSerializer, include: [:uploader])  
  end

  # POST /api/v1/workspaces/:workspace_id/assets
  def create
    asset = current_workspace.assets.build(asset_params.except(:file))
    asset.uploaded_by_id = current_user.id
    asset.file.attach(params.dig(:asset, :file)) if params.dig(:asset, :file).present?

    if asset.save
      if asset.file.attached?
        asset.update_columns(
          file_size_bytes: asset.file.blob.byte_size,
          file_format: asset.file.blob.content_type
        )
      end
      render_resource(asset, AssetSerializer, status: :created)
    else
      render json: {
        error: {
          code: "unprocessable_entity",
          message: "Asset creation failed.",
          details: asset.errors.full_messages
        }
      }, status: :unprocessable_entity
    end
  end

  # PATCH /api/v1/workspaces/:workspace_id/assets/:id  
  def update  
    authorize @asset

    if @asset.update(asset_params)  
      render_resource(@asset, AssetSerializer)  
    else  
      render json: {  
        error: {  
          code: "unprocessable_entity",  
          message: "Update failed.",  
          details: @asset.errors.full_messages  
        }  
      }, status: :unprocessable_entity  
    end  
  end

  # DELETE /api/v1/workspaces/:workspace_id/assets/:id  
  def destroy  
    authorize @asset  
    @asset.destroy!  
    render json: { message: "Asset deleted successfully." }, status: :ok  
  end

  private

  def set_asset  
    @asset = current_workspace.assets.find(params[:id])  
  end

  def asset_params
    params.require(:asset).permit(:name, :asset_type, :url, :thumbnail_url,
                                  :file_format, :file_size_bytes, :file, tags: [])
  end
end  
end
end

