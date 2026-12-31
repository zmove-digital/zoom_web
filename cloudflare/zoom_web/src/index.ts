import { createAssets } from 'cloudflare:assets';

// Worker que serve assets estáticos SEM redirecionar index.html para /
// Isso preserva o hash fragment (#type=recovery, #error=...) para detecção
// de links de recuperação de senha no Flutter web.
// O arquivo HTML principal foi renomeado para app.html no build.

export default {
  async fetch(request, env, ctx): Promise<Response> {
    const url = new URL(request.url);
    
    // Para raiz "/" OU "/index.html", servir app.html diretamente
    // Isso preserva o hash fragment no navegador
    if (url.pathname === '/' || url.pathname === '' || url.pathname === '/index.html') {
      const assetRequest = new Request(new URL('/app.html', request.url), {
        method: 'GET',
        headers: request.headers,
      });
      const assetResponse = await env.ASSETS.fetch(assetRequest);
      
      // Retornar o conteúdo com status 200, headers originais
      return new Response(assetResponse.body, {
        status: 200,
        headers: assetResponse.headers,
      });
    }
    
    // Para outros paths, usar o binding ASSETS padrão
    return env.ASSETS.fetch(request);
  },
} satisfies ExportedHandler<Env>;

interface Env {
  ASSETS: Fetcher;
}
