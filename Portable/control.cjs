const fs = require('node:fs')
const path = require('node:path')
const net = require('node:net')
const { randomUUID } = require('node:crypto')

function endpoint(root, create = false) {
  if (process.platform !== 'win32') return path.join(root, 'control.sock')
  const name = path.join(root, 'control.id')
  if (create) fs.writeFileSync(name, randomUUID())
  const id = fs.readFileSync(name, 'utf8')
  if (!/^[a-f0-9-]{36}$/.test(id)) throw Error('Канал команд недоступен')
  return '\\\\.\\pipe\\WIIIII-' + id
}
function listen(root, dispatch) {
  const address = endpoint(root, true)
  if (process.platform !== 'win32' && fs.existsSync(address) && fs.lstatSync(address).isSocket())
    fs.unlinkSync(address)
  const server = net.createServer(socket => {
    socket.setEncoding('utf8').setTimeout(12000, () => socket.destroy())
    socket.on('error', () => socket.destroy())
    let input = ''
    socket.on('data', async chunk => {
      input += chunk
      if (input.length > 65536) return socket.destroy()
      if (!input.includes('\n')) return
      socket.pause()
      try {
        const args = JSON.parse(input)
        if (!Array.isArray(args) || !args.every(x => typeof x === 'string')) throw Error('Неверная команда')
        socket.end(JSON.stringify(await dispatch(args)) + '\n')
      } catch (error) { socket.end(JSON.stringify({ ok: false, error: error.message }) + '\n') }
    })
  })
  server.on('error', error => console.error(error.message))
  server.listen(address)
  return server
}
async function send(root, args) {
  const socket = net.createConnection(endpoint(root))
  socket.setTimeout(12000, () => socket.destroy(Error('Нет ответа от WIIIII')))
  socket.write(JSON.stringify(args) + '\n')
  let data = ''
  for await (const chunk of socket.setEncoding('utf8')) data += chunk
  return JSON.parse(data)
}
module.exports = { listen, send }
