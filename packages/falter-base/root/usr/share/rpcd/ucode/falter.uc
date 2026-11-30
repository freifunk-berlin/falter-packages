'use strict';

const fs = require('fs');

const methods = {
  getConfig: {
    call: function(request) {
      s = fs.readfile("/etc/freifunk/config.json");
      if (!s) return { error: fs.error() };
      try {
        return json(s);
      } catch (e) {
        return { error: sprintf("error parsing /etc/freifunk/config.json: %s - %s", e.type, e.message) };
      }
    }
  },
  setConfig: {
    args: { data: {} },
    call: function(request) {
      return { input_data: request.args.data };
    }
  },
};

return { falter: methods };
