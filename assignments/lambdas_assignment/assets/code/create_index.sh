sudo tee /var/www/html/index.html > /dev/null << 'EOF'
<!DOCTYPE html>
<html lang="es">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Práctica 3 - Red Social AWS</title>
  <link rel="stylesheet" href="styles.css">
</head>
<body>
  <header class="topbar">
    <div>
      <span class="brand">Red Social AWS</span>
      <span class="badge">Opción B · Sesiones</span>
    </div>
    <div id="user-bar" class="user-bar hidden">
      <span id="current-user"></span>
      <button id="btn-logout" class="btn-secondary" type="button">Cerrar sesión</button>
    </div>
  </header>

  <main class="container">
    <!-- VISTA DE LOGIN -->
    <section id="login-view" class="card">
      <h2>Iniciar sesión</h2>
      <form id="login-form">
        <label for="username">Usuario</label>
        <input type="text" id="username" placeholder="leon1 o leon2" required autocomplete="username">

        <label for="password">Contraseña</label>
        <input type="password" id="password" placeholder="••••••••" required autocomplete="current-password">

        <button type="submit" id="btn-login" class="btn-primary">Entrar</button>
      </form>
      <div id="login-msg" class="msg hidden"></div>
    </section>

    <!-- VISTA PRINCIPAL (MURO PRIVADO) -->
    <section id="app-view" class="hidden">
      <div class="card">
        <h2>Nueva publicación</h2>
        <form id="post-form">
          <label for="post-text">Mensaje</label>
          <textarea id="post-text" rows="3" maxlength="1000" placeholder="¿Qué estás pensando? (máx. 1000 caracteres)"></textarea>
          <div class="char-counter"><span id="char-count">0</span> / 1000</div>

          <div class="file-row">
            <label for="post-file">Adjuntar imagen (JPEG, PNG, WebP ≤ 10 MiB) o vídeo (MP4 ≤ 50 MiB)</label>
            <input type="file" id="post-file" accept="image/jpeg,image/png,image/webp,video/mp4">
          </div>

          <button type="submit" id="btn-publish" class="btn-primary">Publicar</button>
        </form>
        <div id="post-msg" class="msg hidden"></div>
      </div>

      <div class="feed-header">
        <h2>Tus publicaciones privadas</h2>
        <button id="btn-refresh" class="btn-secondary" type="button">Actualizar</button>
      </div>
      <div id="feed"></div>
    </section>
  </main>

  <script src="app.js"></script>
</body>
</html>
EOF
