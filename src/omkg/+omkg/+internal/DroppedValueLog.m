classdef (Sealed) DroppedValueLog < handle
% DroppedValueLog - The KG values each read instance did not keep
%
%   KGDeserializer leaves out values that openMINDS cannot hold: a
%   property the type does not have, empty text, and the values it drops
%   to make a node readable (text where a link or a number is expected, an
%   embedded node of an unknown type). The instance that is read lacks
%   them, so saving it with SaveMode Replace would delete them from the
%   KG. This log keeps, for each KG instance read in this MATLAB session,
%   the paths of the properties whose values were left out, so that
%   kgsave can refuse such a Replace.
%
%   The log is kept in memory for the MATLAB session. Reading a KG
%   instance again replaces its entry; a read that leaves nothing out
%   removes it.
%
%   Example:
%       log = omkg.internal.DroppedValueLog.instance();
%       paths = log.lookup("https://kg.ebrains.eu/api/instances/<uuid>");

    properties (Access = private)
        % KG IRI -> string array of property paths
        PathsByIdentifier
    end

    methods (Access = private)
        function obj = DroppedValueLog()
            obj.PathsByIdentifier = containers.Map('KeyType', 'char', 'ValueType', 'any');
        end
    end

    methods (Static)
        function obj = instance(options)
        % instance - Get the log of this MATLAB session
        %
        %   omkg.internal.DroppedValueLog.instance(Reset=true) starts an
        %   empty log first, as tests do.
            arguments
                options.Reset (1,1) logical = false
            end

            persistent singletonInstance

            if options.Reset || isempty(singletonInstance) || ~isvalid(singletonInstance)
                singletonInstance = omkg.internal.DroppedValueLog();
            end
            obj = singletonInstance;
        end
    end

    methods
        function record(obj, identifier, propertyPaths)
        % record - Set the paths left out when the instance was read
        %
        %   An empty propertyPaths removes the instance from the log.
            arguments
                obj (1,1) omkg.internal.DroppedValueLog
                identifier (1,1) string
                propertyPaths (1,:) string
            end

            if isempty(propertyPaths)
                if isKey(obj.PathsByIdentifier, char(identifier))
                    remove(obj.PathsByIdentifier, char(identifier));
                end
            else
                obj.PathsByIdentifier(char(identifier)) = unique(propertyPaths, 'stable');
            end
        end

        function propertyPaths = lookup(obj, identifier)
        % lookup - The paths left out when the instance was read, or empty
            arguments
                obj (1,1) omkg.internal.DroppedValueLog
                identifier (1,1) string
            end

            if isKey(obj.PathsByIdentifier, char(identifier))
                propertyPaths = obj.PathsByIdentifier(char(identifier));
            else
                propertyPaths = string.empty(1, 0);
            end
        end
    end
end
