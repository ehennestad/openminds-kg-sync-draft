function [graph, requested] = pullGraph(identifiers, options)
% pullGraph - Download KG nodes and the nodes they link to, and read them as openMINDS instances
%
% Syntax:
%   [graph, requested] = omkg.internal.kg.pullGraph(identifiers, options)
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
%
% Output Arguments:
%   graph     - Row cell array of every instance read: the requested
%               instances and the linked instances downloaded with them
%   requested - Row cell array of the requested instances that were read,
%               in the order of identifiers
%
% Errors:
%   OMKG:kgpull:NothingRead - none of the requested instances could be read.

    arguments
        identifiers (1,:) string
        options (1,1) omkg.internal.PullOptions
    end

    [kgNodes, numRequestedNodes] = omkg.internal.kg.downloadGraph(identifiers, ...
        NumLinksToResolve=options.NumLinksToResolve, Stage=options.Stage, ...
        Server=options.Server, Client=options.Client);
    graph = omkg.internal.KGDeserializer().deserialize(kgNodes);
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
