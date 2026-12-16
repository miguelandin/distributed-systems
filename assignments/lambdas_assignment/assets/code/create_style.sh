sudo tee /var/www/html/styles.css > /dev/null << 'EOF'
* { box-sizing: border-box; font-family: system-ui, -apple-system, sans-serif; }
body { margin: 0; background: #f3f4f6; color: #1f2937; }
.topbar { background: #111827; color: #fff; padding: 1rem 2rem; display: flex; justify-content: space-between; align-items: center; }
.brand { font-weight: 700; font-size: 1.1rem; }
.badge { background: #2563eb; font-size: 0.75rem; padding: 0.2rem 0.5rem; border-radius: 999px; margin-left: 0.5rem; }
.user-bar { display: flex; align-items: center; gap: 1rem; }
.container { max-width: 720px; margin: 2rem auto; padding: 0 1rem; }
.card { background: #fff; padding: 1.5rem; border-radius: 10px; box-shadow: 0 1px 3px rgba(0,0,0,0.1); margin-bottom: 1.5rem; }
.hidden { display: none !important; }
label { display: block; font-weight: 600; margin: 0.75rem 0 0.25rem; font-size: 0.9rem; }
input[type="text"], input[type="password"], textarea { width: 100%; padding: 0.65rem; border: 1px solid #d1d5db; border-radius: 6px; font-size: 0.95rem; }
.char-counter { text-align: right; font-size: 0.8rem; color: #6b7280; margin-top: 0.25rem; }
.file-row { margin: 0.75rem 0 1rem; }
button { cursor: pointer; border: none; border-radius: 6px; padding: 0.6rem 1.1rem; font-weight: 600; font-size: 0.9rem; }
.btn-primary { background: #2563eb; color: #fff; margin-top: 0.5rem; }
.btn-primary:disabled { opacity: 0.6; cursor: not-allowed; }
.btn-secondary { background: #e5e7eb; color: #111827; }
.msg { padding: 0.65rem; border-radius: 6px; margin-top: 0.75rem; font-size: 0.9rem; }
.msg.error { background: #fee2e2; color: #991b1b; }
.msg.success { background: #dcfce7; color: #166534; }
.feed-header { display: flex; justify-content: space-between; align-items: center; margin-bottom: 1rem; }
.post-card { background: #fff; padding: 1.25rem; border-radius: 10px; box-shadow: 0 1px 3px rgba(0,0,0,0.08); margin-bottom: 1rem; }
.post-meta { display: flex; justify-content: space-between; font-size: 0.85rem; color: #6b7280; margin-bottom: 0.5rem; }
.post-text { margin: 0.5rem 0; white-space: pre-wrap; line-height: 1.45; }
.post-media { max-width: 100%; border-radius: 8px; margin-top: 0.75rem; display: block; }
EOF
