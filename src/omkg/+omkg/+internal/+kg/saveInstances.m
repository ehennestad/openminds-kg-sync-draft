function [ids, log] = saveInstances(instances, options)
% saveInstances - Save openMINDS instances, and the instances they link to, to the KG
%
% Syntax:
%   [ids, log] = omkg.internal.kg.saveInstances(instances, options)
%
% Description:
%   The save path of kgsave and omkg.KGMetadataStore.save. Creates one
%   omkg.internal.KGInstanceWriter for the call, checks a SaveMode Replace
%   with its assertReplaceKeepsValues before anything is written, and saves
%   the instances one at a time in order. Each instance is written once,
%   however often it is reached. Library instances are not written.
%
% Input Arguments:
%   instances - Row cell array of openminds.Node instances
%   options   - omkg.internal.SaveOptions, or a subclass, with every
%               option resolved (see omkg.internal.resolveOptions)
%
% Output Arguments:
%   ids - KG identifiers of the instances, in order (string row)
%   log - Table with one row per instance written or matched to a library
%         instance, the linked instances included, in the order written
%         (see the Log property of omkg.internal.KGInstanceWriter)
%
% Errors:
%   OMKG:kgsave:SaveFailed - saving an instance failed. The message gives
%   its position; the underlying error is ME.cause{1}. The instances before
%   it stay saved. The errors of assertReplaceKeepsValues are raised as
%   they are.

    arguments
        instances (1,:) cell
        options (1,1) omkg.internal.SaveOptions
    end

    writer = omkg.internal.KGInstanceWriter( ...
        'Serializer', omkg.internal.KGSerializer(), ...
        'InstanceClient', options.Client, ...
        'QueryClient', options.QueryClient, ...
        'DefaultServer', options.Server, ...
        'DefaultSpace', options.Space, ...
        'SaveMode', options.SaveMode, ...
        'NewInstanceSaveMode', options.NewInstanceSaveMode, ...
        'Verbose', options.Verbose, ...
        'DryRun', options.DryRun);

    % A dry run leaves the instances as they were, also when it fails
    cleanup = onCleanup(@() writer.undoLocalChanges());
    writer.detachEmbeddedObjects(instances)

    writer.assertReplaceKeepsValues(instances)

    numInstances = numel(instances);
    ids = strings(1, numInstances);
    for i = 1:numInstances
        try
            ids(i) = instances{i}.save(writer);
        catch ME
            saveError = MException("OMKG:kgsave:SaveFailed", ...
                "Failed to save instance %d of %d: %s", i, numInstances, ME.message);
            throw(saveError.addCause(ME))
        end
    end
    writer.warnAboutUnsavedObjects(instances)
    if options.DryRun
        writer.undoLocalChanges()
        ids = reshape(cellfun(@(instance) string(instance.id), instances), 1, []);
    end
    log = writer.Log;
end
