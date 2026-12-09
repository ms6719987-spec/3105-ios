# Contador de usuários ativos

A tela consulta `GET /stats` no mesmo host de `/validate` a cada 30 segundos, enquanto está aberta. Essa rota é uma proposta de integração, não uma confirmação de que já exista no Worker. Também é possível configurar a URL HTTPS completa por meio da chave `TeusActiveUsersURL` no Info.plist.

Resposta esperada: HTTP 200, JSON `{"activeUsers": 427}` (exemplo de formato, não um número real). O campo pode também se chamar `active_users` ou `usuariosAtivos`. Deve conter um inteiro não negativo.

O Worker deve calcular o total de usuários/licenças ativas de acordo com sua base real (não apenas inventar um valor); nenhuma Key nem ID de aparelho é enviada à rota de estatísticas. Em caso de erro, resposta inválida ou rota inexistente, a tela exibe `—`. A validação e a validade das Keys continuam usando `/validate` sem mudanças.
