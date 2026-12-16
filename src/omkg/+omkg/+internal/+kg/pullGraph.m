function [graph, requested, incomingLinks] = pullGraph(identifiers, options, incomingLinksPageSize)
% pullGraph - Download KG nodes and the nodes they link to, and read them as openMINDS instances
%
% Syntax:
%   [graph, requested] = omkg.internal.kg.pullGraph(identifiers, options)
%   [graph, requested, incomingLinks] = omkg.internal.kg.pullGraph(identifiers, options, incomingLinksPageSize)
%
% Description:
%   The read path of kgpull and omkg.KGMetadataStore.load: downloads the
%   nodes with omkg.internal.kg.downloadGraph, following links for
%   options.NumLinksToResolve levels, and builds linked openMINDS
%   instances from them with omkg.internal.KGDeserializer. Nodes that
%   cannot be read are left out and reported in a warning.
%
% Input Arguments:
%   identifiers - KG identifiers (UUIDs or KG IRIs) of the nodes to read
%   options     - omkg.internal.PullOptions, or a subclass, with every
%                 option resolved (see omkg.internal.resolveOptions)
%   incomingLinksPageSize - How many incoming links of each requested
%                 instance to ask for, per property and type of the
%                 linking instance. Default: 0, none.
%
% Output Arguments:
%   graph     - Row cell array of every instance read: the requested
%               instances and the linked instances downloaded with them
%   requested - Row cell array of the requested instances that were read,
%               in the order of identifiers
%   incomingLinks - Table of the links to the requested instances from
%               other KG instances (see omkg.internal.kg.readIncomingLinks)
%
% Errors:
%   OMKG:kgpull:NothingRead - none of the requested instances could be read.

    arguments
        identifiers (1,:) string
        options (1,1) omkg.internal.PullOptions
        incomingLinksPageSize (1,1) double {mustBeNonnegative, mustBeInteger} = 0
    end

    [kgNodes, numRequestedNodes, incomingLinks] = omkg.internal.kg.downloadGraph(identifiers, ...
        NumLinksToResolve=options.NumLinksToResolve, Stage=options.Stage, ...
        IncomingLinksPageSize=incomingLinksPageSize, ...
        Server=options.Server, Client=options.Client);
    % MATLAB builds instances of one class in a row about twice as fast as
    % instances whose classes alternate: on a recording of 2,102 KG nodes
    % of 169 types, every function of the read made the same calls and
    % took about twice as long in download order as sorted by type. The
    % requested instances are found by identifier below, so the order the
    % nodes are read in does not reach the caller.
    graph = omkg.internal.KGDeserializer().deserialize(sortByType(kgNodes));
    graph = reshape(graph, 1, []);

    % The requested instances, in the order the KG returned them, which is
    % the order they were asked for. An instance that could not be read is
    % not in the graph.
    graphIds = string(cellfun(@(instance) char(instance.id), graph, 'UniformOutput', false));
    requestedIds = string(cellfun(@(node) char(node.at_id), kgNodes(1:numRequestedNodes), ...
        'UniformOutput', false));
    [isRead, position] = ismember(requestedIds, graphIds);

    if ~any(isRead)
        error('OMKG:kgpull:NothingRead', ...
            ['None of the requested instances could be read. The warning ', ...
            'above says why for each one.'])
    end

    requested = reshape(graph(position(isRead)), 1, []);
end

function kgNodes = sortByType(kgNodes)
% sortByType - Order KG nodes by their first type IRI, keeping the order within a type
    typeNames = strings(size(kgNodes));
    for i = 1:numel(kgNodes)
        % A node without a type is reported as unreadable by the
        % deserializer, wherever it is placed.
        if isfield(kgNodes{i}, 'at_type') && ~isempty(kgNodes{i}.at_type)
            nodeTypes = string(kgNodes{i}.at_type);
            typeNames(i) = nodeTypes(1);
        end
    end
    [~, order] = sort(typeNames);
    kgNodes = kgNodes(order);
end
