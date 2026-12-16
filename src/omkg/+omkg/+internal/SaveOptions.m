classdef SaveOptions < omkg.internal.ConnectionOptions
% SaveOptions - The name-value arguments of kgsave
%
%   Space               - KG space for new instances. Empty (default):
%                         the "DefaultSpace" preference.
%   SaveMode            - How an instance with a KG identifier is written.
%                         Default: omkg.enum.SaveMode.Update
%   NewInstanceSaveMode - "match" or "create", for an instance without a
%                         KG identifier. Empty (default): the
%                         "NewInstanceSaveMode" preference.
%   QueryClient         - KG query API client used by "match". Empty
%                         (default): a new ebrains.kg.api.QueriesClient.
%   Verbose             - Print what is saved. Default: true
%   DryRun              - Run the save without writing: queries and checks
%                         run, and the log describes the writes that would
%                         be made. Default: false
%
%   Server and Client are described in omkg.internal.ConnectionOptions.
%
%   See also kgsave, omkg.internal.resolveOptions

    properties
        Space string {mustBeScalarOrEmpty} = string.empty
        SaveMode (1,1) omkg.enum.SaveMode = omkg.enum.SaveMode.Update
        NewInstanceSaveMode string ...
            {mustBeScalarOrEmpty, mustBeMember(NewInstanceSaveMode, ["match", "create"])} = string.empty
        QueryClient ebrains.kg.api.QueriesClient {mustBeScalarOrEmpty} = ebrains.kg.api.QueriesClient.empty
        Verbose (1,1) logical = true
        DryRun (1,1) logical = false
    end
end
