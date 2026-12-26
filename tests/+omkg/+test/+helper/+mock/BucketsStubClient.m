classdef BucketsStubClient < ebrains.bucket.api.BucketsClient
% BucketsStubClient - A data-proxy client that lists given objects and sends no request
%
%   Answers getBucketStat and listObjects from the object names and sizes
%   it is created with, in the shape the data-proxy listing returns, and
%   records the bucket and prefix of each listing. Other methods are those
%   of BucketsClient and send real requests, so tests use it only for what
%   lists a bucket: ebrains.bucket.sync.fromBucket with DryRun=true and
%   ebrains.bucket.createVirtualBucket.
%
%   Example:
%       client = omkg.test.helper.mock.BucketsStubClient(["a.txt", "sub/b.txt"], [3, 5]);
%       ebrains.bucket.createVirtualBucket("my-bucket", folder, Client=client)

    properties (SetAccess = private)
        % ObjectNames - Object names of the bucket, sorted
        ObjectNames (1,:) string

        % ObjectSizes - Size in bytes of each object
        ObjectSizes (1,:) double

        % ListedBuckets - Bucket name of each listObjects call
        ListedBuckets (1,:) string = string.empty(1, 0)

        % ListedPrefixes - Prefix of each listObjects call, "" when none was given
        ListedPrefixes (1,:) string = string.empty(1, 0)
    end

    methods
        function obj = BucketsStubClient(objectNames, objectSizes)
            arguments
                objectNames (1,:) string
                objectSizes (1,:) double
            end
            [obj.ObjectNames, order] = sort(objectNames);
            obj.ObjectSizes = objectSizes(order);
        end

        function bucketStat = getBucketStat(obj, bucketName)
            arguments
                obj (1,1) omkg.test.helper.mock.BucketsStubClient
                bucketName (1,1) string %#ok<INUSA>
            end
            bucketStat = struct("objects_count", numel(obj.ObjectNames), "bytes", sum(obj.ObjectSizes));
        end

        function page = listObjects(obj, bucketName, optionalParams, options)
            arguments
                obj (1,1) omkg.test.helper.mock.BucketsStubClient
                bucketName (1,1) string
                optionalParams.prefix (1,1) string = ""
                optionalParams.delimiter (1,1) string
                optionalParams.marker (1,1) string = ""
                optionalParams.limit (1,1) int32 = 10000
                % Taken as ebrains.bucket.api.BucketsClient takes it; the stub
                % never times out, so it has no effect
                options.RetryAfterTimeout (1,1) logical = true %#ok<INUSA>
            end
            obj.ListedBuckets(end+1) = bucketName;
            obj.ListedPrefixes(end+1) = optionalParams.prefix;

            isListed = startsWith(obj.ObjectNames, optionalParams.prefix) ...
                & obj.ObjectNames > optionalParams.marker;
            indices = find(isListed, optionalParams.limit);
            objects = struct("name", cellstr(obj.ObjectNames(indices)), ...
                "bytes", num2cell(obj.ObjectSizes(indices)), ...
                "last_modified", "2025-01-22T18:18:14", ...
                "hash", "", ...
                "content_type", "application/octet-stream");
            page = struct("objects", reshape(objects, [], 1));
        end
    end
end
