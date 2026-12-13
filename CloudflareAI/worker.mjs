export default { async fetch(request, env) {
 if (request.method !== 'POST') return Response.json({error:'POST required'}, {status:405});
 if (!env.CHAT_TOKEN || request.headers.get('Authorization') !== `Bearer ${env.CHAT_TOKEN}`) return Response.json({error:'Unauthorized'}, {status:401});
 try {
 const raw = await request.text(); if (raw.length > 50000) return Response.json({error:'Too large'}, {status:413});
 const {messages} = JSON.parse(raw);
 if (!Array.isArray(messages) || !messages.length || messages.length > 20 || !messages.every(m => m && ['user','assistant'].includes(m.role) && typeof m.content === 'string' && m.content.length <= 8000)) return Response.json({error:'Invalid messages'}, {status:400});
 const result = await env.AI.run('@cf/meta/llama-3.3-70b-instruct-fp8-fast', {messages:[{role:'system',content:'VocÃª Ã© um assistente Ãºtil. Responda no idioma do usuÃ¡rio.'}, ...messages],max_tokens:1024});
 if (typeof result.response !== 'string') throw Error('Invalid model response');
 return Response.json({response:result.response});
 } catch (err) { console.error(err); return Response.json({error:'Falha na IA'}, {status:502}); }
}};


