function [kgNodes, numRequestedNodes, incomingLinks] = downloadGraph(identifiers, options)
% downloadGraph - Download KG nodes and the nodes they link to, up to a depth
%
% Syntax:
%   [kgNodes, numRequestedNodes, incomingLinks] = omkg.internal.kg.downloadGraph(identifiers, Name, Value)
%
% Description:
%   Downloads the nodes with the given identifiers, then follows their
%   links for NumLinksToResolve levels, one bulk request per level. The
%   result is the raw material for omkg.internal.KGDeserializer, which
%   builds the instances and wires the links between them.
%
%   Only links to KG instances are followed. A link to any other IRI (an
%   openMINDS instance, a DOI, a web page) is left for openMINDS to keep as
%   a reference or resolve from its instance library.
%
%   Library instances: a link to a KG node that is an instance of the
%   openMINDS instance library (a species, a unit, a license, a brain
%   atlas version) is read as the matching instance of the local library.
%   To know which links those are, the nodes behind links on properties
%   that accept a type with library instances are downloaded once and
%   remembered in omkg.internal.ControlledInstanceCache, whatever the
%   depth. Such a node is not part of the result when the library has its
%   instance. A requested node that is a library instance is remembered
%   too, and stays part of the result with its KG IRI.
%
%   A linked node that the KG does not return is reported with a warning
%   and left out; the link to it stays a reference.
%
% Input Arguments:
%   identifiers - KG identifiers (UUIDs or KG IRIs) of the nodes to download
%
% Name-Value Arguments:
%   NumLinksToResolve - How many levels of links to follow. Default: 0
%   IncomingLinksPageSize - How many incoming links of the requested nodes
%            to ask for, per property and type of the linking instance.
%            Default: 0, i.e. none are asked for.
%   Stage  - Stages to look in, in order of preference
%   Server - KG server
%   Client - KG API client (ebrains.kg.api.InstancesClient)
%
% Output Arguments:
%   kgNodes - Row cell array of simplified KG nodes (see
%       omkg.internal.kg.simplifyNode), the requested nodes first, in the
%       order the KG returned them.
%   numRequestedNodes - How many of kgNodes, from the first, are the
%       requested nodes. The KG may answer a request with a node whose @id
%       differs from the identifier asked for, so callers find the
%       requested nodes by position, not by identifier.
%   incomingLinks - Table of the links to the requested nodes from other
%       KG instances (see omkg.internal.kg.readIncomingLinks); empty unless
%       IncomingLinksPageSize is above 0.

    arguments
        identifiers (1,:) string
        options.NumLinksToResolve (1,1) double {mustBeNonnegative, mustBeInteger} = 0
        options.IncomingLinksPageSize (1,1) double {mustBeNonnegative, mustBeInteger} = 0
        options.Stage (1,:) ebrains.kg.enum.KGStage {mustBeNonempty} = ["IN_PROGRESS", "RELEASED"]
        options.Server (1,1) ebrains.kg.enum.KGServer = omkg.getpref("DefaultServer")
        options.Client (1,1) ebrains.kg.api.InstancesClient = ebrains.kg.api.InstancesClient()
    end

    cache = omkg.internal.ControlledInstanceCache.instance();
    requestedUUIDs = arrayfun(@omkg.internal.util.getIdentifierUUID, identifiers);
    requestedIRIs = omkg.internal.constants.KgInstanceIRIPrefix + "/" + requestedUUIDs;

    % The requested nodes, all read through the bulk endpoint. A node the
    % KG does not return in any stage is left out: with a warning when
    % several are requested, silently when one is, and the caller reports
    % that nothing was read.
    incomingLinksRequest = {};
    if options.IncomingLinksPageSize > 0
        incomingLinksRequest = {"returnIncomingLinks", true, ...
            "incomingLinksPageSize", options.IncomingLinksPageSize};
    end
    if isscalar(requestedUUIDs)
        requestedNodes = fetchOneNode(options.Client, requestedUUIDs, options.Stage, ...
            incomingLinksRequest, options.Server);
    else
        requestedNodes = options.Client.getInstancesBulk( ...
            requestedUUIDs, options.Stage, incomingLinksRequest{:}, "Server", options.Server);
    end

    % The incoming links sit in a KG field that simplifying removes.
    requestedNodes = asRow(requestedNodes);
    incomingLinks = omkg.internal.kg.readIncomingLinks(requestedNodes);

    % A requested node may itself be a library instance that another node
    % links to. It is not downloaded again as a linked node, so its
    % openMINDS IRI is recorded here, before simplifying removes it.
    requestedNodes = omkg.internal.conversion.normalizeJsonLdKeywords(requestedNodes);
    recordControlledInstances(requestedNodes, cache);
    kgNodes = asRow(omkg.internal.kg.simplifyNode(requestedNodes));
    numRequestedNodes = numel(kgNodes);

    downloadedIRIs = unique([requestedIRIs, nodeIds(kgNodes)], 'stable');
    newNodes = kgNodes;

    for level = 0:options.NumLinksToResolve
        [linkIRIs, libraryLinkIRIs] = omkg.internal.kg.listLinks(newNodes);

        if level < options.NumLinksToResolve
            linksToFollow = setdiff(linkIRIs, downloadedIRIs, 'stable');
        else
            linksToFollow = string.empty(1, 0);
        end
        unknownLibraryLinks = libraryLinkIRIs( ...
            ~cache.isKnown(libraryLinkIRIs) & ~ismember(libraryLinkIRIs, downloadedIRIs));

        linksToDownload = unique([linksToFollow, unknownLibraryLinks], 'stable');
        if isempty(linksToDownload)
            break
        end

        fetchedNodes = fetchNodes(options.Client, linksToDownload, options.Stage, options.Server);
        downloadedIRIs = [downloadedIRIs, linksToDownload]; %#ok<AGROW>

        % The openMINDS IRI of a controlled instance sits in a KG
        % bookkeeping field (schema.org identifier), so it is read before
        % the nodes are simplified.
        isLibraryInstance = recordControlledInstances(fetchedNodes, cache);
        fetchedNodes = omkg.internal.kg.simplifyNode(fetchedNodes);
        if isempty(fetchedNodes)
            break % None of the links could be retrieved
        end

        % A node joins the graph when its link is followed, unless the
        % library has it: the link to it is then read as the library
        % instance.
        fetchedIRIs = nodeIds(fetchedNodes);
        isFollowed = ismember(fetchedIRIs, linksToFollow);
        newNodes = fetchedNodes(isFollowed & ~isLibraryInstance);
        kgNodes = [kgNodes, newNodes]; %#ok<AGROW>
    end
end

function ids = nodeIds(kgNodes)
% nodeIds - The @id of each node, as a string row
    ids = string(cellfun(@(node) char(node.at_id), kgNodes, 'UniformOutput', false));
    ids = reshape(ids, 1, []);
end

function nodes = asRow(nodes)
    if ~iscell(nodes)
        nodes = num2cell(nodes);
    end
    nodes = reshape(nodes, 1, []);
end

function kgNode = fetchOneNode(client, uuid, stages, requestOptions, server)
% fetchOneNode - Read one node through the bulk endpoint, one stage at a time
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
%   Returns the decoded node, or {} when no stage holds it.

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

function kgNodes = fetchNodes(client, kgIRIs, stage, server)
% fetchNodes - Download linked nodes, leaving out those the KG does not return
%
%   A request for several identifiers leaves out those the KG cannot
%   return, while a request for one identifier is answered with an error.
%   A linked node that cannot be retrieved is treated the same way in both
%   cases: reported with a warning and left out, so that one dead link
%   does not abort the pull. The nodes are returned with their keywords
%   normalized (at_id, at_type) but not simplified otherwise.

    try
        kgNodes = client.getInstancesBulk(kgIRIs, stage, "Server", server);
    catch ME
        if strcmp(ME.identifier, 'EBRAINS:KG_API:getInstance:NotFound')
            warning('OMKG:downloadGraph:LinkedInstanceNotFound', ...
                'Failed to retrieve the linked instance "%s": %s', ...
                strjoin(kgIRIs, ", "), ME.message)
            kgNodes = cell(1, 0);
            return
        end
        rethrow(ME)
    end
    kgNodes = asRow(omkg.internal.conversion.normalizeJsonLdKeywords(asRow(kgNodes)));
end

function isLibraryInstance = recordControlledInstances(kgNodes, cache)
% recordControlledInstances - Remember the openMINDS IRI of each controlled instance
%
%   Returns, per node, whether it is a controlled instance that the local
%   openMINDS library has. kgNodes are nodes as downloaded, with their
%   keywords normalized but not yet simplified: the KG keeps the openMINDS
%   IRI of a controlled instance in schema.org identifier, which
%   simplifyNode removes.

    isLibraryInstance = false(1, numel(kgNodes));
    [kgIRIs, openMindsIRIs] = deal(string.empty(1, 0));

    for i = 1:numel(kgNodes)
        openMindsIRI = omkg.internal.conversion.getControlledInstanceIRI(kgNodes{i});
        if strlength(openMindsIRI) == 0
            continue % Not a controlled instance
        end
        kgIRIs(end+1) = string(kgNodes{i}.at_id); %#ok<AGROW>
        openMindsIRIs(end+1) = openMindsIRI; %#ok<AGROW>
        isLibraryInstance(i) = omkg.internal.conversion.isControlledInstanceName(openMindsIRI);
    end

    cache.record(kgIRIs, openMindsIRIs);
end
