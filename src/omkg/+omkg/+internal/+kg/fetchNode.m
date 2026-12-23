function kgNode = fetchNode(client, uuid, stages, requestOptions, server)
% fetchNode - Read one node through the bulk endpoint, one stage at a time
%
%   kg-core's GET /instances/{id} checks the MINIMAL_READ right on the
%   instance's space before it looks at the stage, so a user without
%   curator rights there is refused (HTTP 403) in every stage. The bulk
%   endpoint (POST /instancesByIds) checks the read right of the stage
%   asked for, so it returns the released version to that user.
%   getInstancesBulk sends a single identifier to GET /instances/{id};
%   with RawOutput it sends it to the bulk endpoint, for one stage per
%   request. (kg-core source at commit 0994808.)
%
%   Returns the node as jsondecode reads it, or {} when no stage holds it.
%
% Input Arguments:
%   client - KG API client (ebrains.kg.api.InstancesClient)
%   uuid - UUID of the node
%   stages - Stages to look in, in order of preference
%   requestOptions - Cell array of further name-value arguments for
%       getInstancesBulk
%   server - KG server

    kgNode = {};
    for stage = reshape(stages, 1, [])
        body = client.getInstancesBulk(uuid, stage, requestOptions{:}, ...
            "Server", server, "RawOutput", true);
        response = jsondecode(char(body));
        % The response holds one entry, keyed by the UUID.
        if isstruct(response.data)
            entries = struct2cell(response.data);
            if ~isempty(entries) && isfield(entries{1}, "data") && ~isempty(entries{1}.data)
                kgNode = entries{1}.data;
                return
            end
        end
    end
end
