require('dotenv').config();
const http = require('http');
const app = require('./src/app');
const connectDB = require('./src/config/db');
const { initSocket } = require('./src/services/socketService');

const PORT = process.env.PORT || 5050;

const server = http.createServer(app);
const io = initSocket(server);

// Connect Database and Start Server
connectDB().then(() => {
  if (process.env.NODE_ENV !== 'test') {
    server.listen(PORT, () => {
      console.log(`[GuardianX Server] Running on port ${PORT} in ${process.env.NODE_ENV || 'development'} mode.`);
      console.log(`[GuardianX Socket.IO] Real-time engine active on port ${PORT}.`);
    });
  }
});

module.exports = { app, server, io };
