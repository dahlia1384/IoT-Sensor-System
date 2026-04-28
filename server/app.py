from flask import Flask, request, jsonify, render_template_string
import db
from config import HOST, PORT

app = Flask(__name__)
db.init_db()

_DASHBOARD = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>IoT Sensor Dashboard</title>
<meta http-equiv="refresh" content="2">
<script src="https://cdn.jsdelivr.net/npm/chart.js@4"></script>
<style>
  *{box-sizing:border-box;margin:0;padding:0}
  body{font-family:monospace;background:#111;color:#ddd;padding:16px}
  h1{color:#0af;margin-bottom:8px}
  #meta{color:#666;font-size:.85em;margin-bottom:16px}
  .grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(200px,1fr));gap:10px;margin-bottom:24px}
  .card{border:1px solid #333;padding:12px;border-radius:4px;background:#1a1a1a}
  .card.alarm{border-color:#f44;background:#1f0a0a}
  .label{font-size:.8em;color:#888;margin-bottom:4px}
  .val{font-size:1.9em;font-weight:bold;color:#0f0}
  .card.alarm .val{color:#f44}
  .sub{font-size:.8em;color:#555;margin-top:4px}
  .warn{color:#f80;font-size:.85em;margin-top:4px}
  .chart-box{background:#1a1a1a;border:1px solid #333;border-radius:4px;padding:16px}
  canvas{max-height:260px}
</style>
</head>
<body>
<h1>IoT Sensor System</h1>
<div id="meta">Loading...</div>
<div class="grid" id="cards"></div>
<div class="chart-box"><canvas id="chart"></canvas></div>
<script>
let chartInst = null;
async function refresh(){
  const [sensors,stats,hist] = await Promise.all([
    fetch('/api/sensors').then(r=>r.json()),
    fetch('/api/status').then(r=>r.json()),
    fetch('/api/sensors/0/history?limit=60').then(r=>r.json()),
  ]);
  document.getElementById('meta').textContent =
    `readings: ${stats.total_readings}  |  active channels: ${stats.active_channels}  |  ${new Date().toLocaleTimeString()}`;
  document.getElementById('cards').innerHTML = sensors.map(s=>`
    <div class="card${s.alarm?' alarm':''}">
      <div class="label">ch${s.channel}</div>
      <div class="label">${s.name||'sensor'}</div>
      <div class="val">${s.mv} mV</div>
      <div class="sub">raw: ${s.raw}</div>
      ${s.alarm?'<div class="warn">&#9888; ALARM</div>':''}
    </div>`).join('');
  const labels = [...hist].reverse().map(r=>new Date(r.ts_server*1000).toLocaleTimeString());
  const values = [...hist].reverse().map(r=>r.mv);
  if(chartInst) chartInst.destroy();
  chartInst = new Chart(document.getElementById('chart'),{
    type:'line',
    data:{labels,datasets:[{label:'CH0 voltage (mV)',data:values,
      borderColor:'#0af',backgroundColor:'rgba(0,170,255,.08)',tension:.3,pointRadius:2}]},
    options:{plugins:{legend:{labels:{color:'#aaa'}}},
      scales:{x:{ticks:{color:'#555'},grid:{color:'#222'}},
              y:{ticks:{color:'#555'},grid:{color:'#222'}}}}
  });
}
refresh();
</script>
</body>
</html>"""

@app.get("/")
def dashboard():
    return render_template_string(_DASHBOARD)

@app.post("/api/data")
def ingest():
    payload = request.get_json(force=True, silent=True)
    if not payload:
        return jsonify({"error": "invalid JSON"}), 400
    sensors = payload.get("sensors", [])
    if not sensors:
        return jsonify({"error": "no sensor data"}), 400
    db.insert_readings(payload.get("seq", 0), sensors)
    return jsonify({"ok": True, "count": len(sensors)})

@app.get("/api/sensors")
def list_sensors():
    return jsonify(db.get_latest())

@app.get("/api/sensors/<int:channel>/history")
def sensor_history(channel):
    limit = min(int(request.args.get("limit", 100)), 1000)
    return jsonify(db.get_history(channel, limit))

@app.get("/api/status")
def status():
    return jsonify(db.get_stats())

if __name__ == "__main__":
    app.run(host=HOST, port=PORT)
