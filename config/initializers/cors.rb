Rails.application.config.middleware.insert_before 0, Rack::Cors do
allow do
origins(
ENV.fetch("FRONTEND_URL", "http://localhost:3001"),
"https://app.ollie.social",
"https://ollie.social"
)

resource "*",  
  headers: :any,  
  methods: [:get, :post, :put, :patch, :delete, :options, :head],  
  expose: ["Authorization", "X-Total-Count", "X-Total-Pages", "X-Page", "X-Per-Page"],  
  credentials: true,  
  max_age: 86400  
end
end

