classdef (Sealed) KGMetadataStore < openminds.interface.MetadataStore
% KGMetadataStore - Load an openminds.Collection from the EBRAINS Knowledge Graph and save it back
%
% Syntax:
%   store = omkg.KGMetadataStore(Name=Value)
%
% Description:
%   A metadata store for openminds.Collection. load downloads the KG
%   instances named by Identifiers, and the instances they link to, as
%   kgpull does; save writes the instances of a collection, as kgsave
%   does. Both use the same code as kgpull and kgsave, and the options
%   have the same names, defaults and validation. Use kgpull and kgsave
%   for single instances, and this store to work on a whole collection.
%
% Name-Value Arguments:
%   Identifiers       - KG identifiers (UUIDs or KG IRIs) of the instances
%                       load downloads. Default: none.
%   NumLinksToResolve - Levels of links load downloads, as for kgpull.
%                       Default: 0
%   Stage             - Stages load looks in, as for kgpull.
%                       Default: ["RELEASED", "IN_PROGRESS"]
%   Space, SaveMode, NewInstanceSaveMode, QueryClient, Verbose, DryRun
%                     - As for kgsave.
%   Server, Client    - KG server and API client, as for kgpull and kgsave.
%
%   The options are fixed when the store is created.
%
% Examples:
%   % Download a dataset version with two levels of links into a collection
%   store = omkg.KGMetadataStore(Identifiers=datasetVersionId, NumLinksToResolve=2);
%   collection = openminds.Collection.fromStore(store);
%
%   % Edit an instance and save the collection back to the KG
%   collection.save()
%
% See also kgpull, kgsave, openminds.Collection

    properties (SetAccess = private)
        % Identifiers - KG identifiers of the instances load downloads
        Identifiers (1,:) string
    end

    properties (Access = private)
        Options omkg.internal.StoreOptions
    end

    methods
        function obj = KGMetadataStore(options)
            arguments
                options.?omkg.internal.StoreOptions
            end
            obj.Options = omkg.internal.resolveOptions("omkg.internal.StoreOptions", options);
            obj.Identifiers = obj.Options.Identifiers;
        end

        function instances = load(obj)
        % load - Download the instances named by Identifiers, and their links up to NumLinksToResolve
        %
        %   instances = store.load() returns a row cell array with every
        %   instance read: the instances named by Identifiers and the
        %   linked instances downloaded with them. openminds.Collection
        %   calls it to load from the store.
        %
        %   Errors with OMKG:KGMetadataStore:NoIdentifiers when the store
        %   names no identifiers, and with OMKG:kgpull:NothingRead when
        %   none of them could be read.
            if isempty(obj.Identifiers)
                error("OMKG:KGMetadataStore:NoIdentifiers", ...
                    "The store names no instances to load. Create it with Identifiers=<KG identifiers>.")
            end
            omkg.internal.checkEnvironment()
            instances = omkg.internal.kg.pullGraph(obj.Identifiers, obj.Options);
        end

        function ids = save(obj, instances)
        % save - Save instances to the KG
        %
        %   ids = store.save(instances) saves an openminds.Node array or a
        %   cell array of instances, as kgsave does, and returns their KG
        %   identifiers. openminds.Collection calls it with every node of
        %   the collection; library instances among them are not written,
        %   and an instance linked from several nodes is written once.
            arguments
                obj (1,1) omkg.KGMetadataStore
                instances
            end
            omkg.internal.checkEnvironment()
            if ~iscell(instances)
                instances = num2cell(instances);
            end
            ids = omkg.internal.kg.saveInstances(reshape(instances, 1, []), obj.Options);
        end
    end
end
