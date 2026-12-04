# frozen_string_literal: true

class PixelSnippetService
  def self.generate(pixel_id:, api_base_url:)
    tracking_url = "#{api_base_url}/pixel/#{pixel_id}/track.gif"
    identify_url = "#{api_base_url}/pixel/#{pixel_id}/identify"

    <<~HTML
      <!-- olli Pixel Tracking -->
      <script>
      (function(w,d,s,o){
        w['olliPixel']=o;
        w[o]=w[o]||function(){(w[o].q=w[o].q||[]).push(arguments)};
        w[o].l=Date.now();

        var pixelId='#{pixel_id}';
        var trackUrl='#{tracking_url}';
        var identifyUrl='#{identify_url}';

        // Generate or retrieve visitor ID
        var storageKey='olli_vid';
        var vid=localStorage.getItem(storageKey);
        if(!vid){
          vid='v_'+Math.random().toString(36).substr(2,9)+Date.now().toString(36);
          localStorage.setItem(storageKey,vid);
        }

        // Track page view
        function trackPageView(){
          var img=new Image();
          img.src=trackUrl
            +'?visitor_id='+encodeURIComponent(vid)
            +'&url='+encodeURIComponent(w.location.href)
            +'&referrer='+encodeURIComponent(d.referrer)
            +'&t='+Date.now();
        }

        // Identify visitor. A form-encoded body is CORS-safelisted, so the
        // beacon is sent from any site, and the API reads the fields.
        function identifyVisitor(data){
          var payload=Object.assign({visitor_id:vid},data);
          var body=new URLSearchParams();
          Object.keys(payload).forEach(function(key){
            if(payload[key]!=null){body.append(key,payload[key]);}
          });
          if(navigator.sendBeacon){
            navigator.sendBeacon(identifyUrl,body);
          }else{
            var xhr=new XMLHttpRequest();
            xhr.open('POST',identifyUrl,true);
            xhr.setRequestHeader('Content-Type','application/x-www-form-urlencoded;charset=UTF-8');
            xhr.send(body.toString());
          }
        }

        // Process command queue
        w[o]=function(){
          var args=Array.prototype.slice.call(arguments);
          var cmd=args[0];
          if(cmd==='track'&&args[1]==='pageview'){trackPageView();}
          if(cmd==='identify'){identifyVisitor(args[1]||{});}
        };

        // Process any queued commands
        var q=w['olliPixel']&&w['olliPixel'].q||[];
        for(var i=0;i<q.length;i++){w[o].apply(null,q[i]);}

        // Auto-track on page load
        trackPageView();

        // Track SPA navigation
        var pushState=history.pushState;
        history.pushState=function(){
          pushState.apply(history,arguments);
          setTimeout(trackPageView,100);
        };
        w.addEventListener('popstate',function(){setTimeout(trackPageView,100);});
      }(window,document,'script','olli'));
      </script>
      <!-- End olli Pixel -->
    HTML
  end
end
